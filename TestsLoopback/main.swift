// Manual OFF / ON / OFF acceptance probe. No PF, profile, network settings or
// helper IPC is accessed. All sockets are local loopback with ephemeral ports.
import Foundation
import Darwin

struct ProbeError: Error, CustomStringConvertible {
    let operation: String
    let code: Int32
    var description: String { "\(operation): errno \(code) (\(String(cString: strerror(code))))" }
}
func requireZero(_ result: Int32, _ operation: String) throws {
    guard result == 0 else { throw ProbeError(operation: operation, code: errno) }
}
func withAddress<T,R>(_ address: inout T, _ body:(UnsafeMutablePointer<sockaddr>,socklen_t)->R) -> R {
    return withUnsafeMutablePointer(to:&address) {
        $0.withMemoryRebound(to:sockaddr.self,capacity:1) { body($0,socklen_t(MemoryLayout<T>.size)) }
    }
}
func setTimeouts(_ fd: Int32) throws {
    var timeout = timeval(tv_sec:2,tv_usec:0)
    var noSignal: Int32 = 1
    try requireZero(setsockopt(fd,SOL_SOCKET,SO_SNDTIMEO,&timeout,socklen_t(MemoryLayout<timeval>.size)),"SO_SNDTIMEO")
    try requireZero(setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&timeout,socklen_t(MemoryLayout<timeval>.size)),"SO_RCVTIMEO")
    try requireZero(setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&noSignal,4),"SO_NOSIGPIPE")
}
func waitReady(_ fd: Int32, _ events: Int16, _ label: String) throws {
    let deadline = DispatchTime.now().uptimeNanoseconds + 3_000_000_000
    while true {
        let now = DispatchTime.now().uptimeNanoseconds
        guard now < deadline else { throw ProbeError(operation:label,code:ETIMEDOUT) }
        let remaining = Int32(max(1,(deadline-now)/1_000_000))
        var request = pollfd(fd:fd,events:events,revents:0)
        let result = poll(&request,1,remaining)
        if result > 0 { return }
        if result == 0 { throw ProbeError(operation:label,code:ETIMEDOUT) }
        if errno != EINTR { throw ProbeError(operation:label,code:errno) }
    }
}
func connectBounded<T>(_ fd:Int32,_ address:inout T) throws {
    let old = fcntl(fd,F_GETFL,0)
    guard old >= 0 else { throw ProbeError(operation:"fcntl F_GETFL",code:errno) }
    try requireZero(fcntl(fd,F_SETFL,old | O_NONBLOCK),"fcntl O_NONBLOCK")
    let result = withAddress(&address) { Darwin.connect(fd,$0,$1) }
    if result != 0 {
        let code = errno
        guard code == EINPROGRESS || code == EWOULDBLOCK else { throw ProbeError(operation:"connect",code:code) }
        try waitReady(fd,Int16(POLLOUT),"connect timeout")
        var error: Int32 = 0, size = socklen_t(MemoryLayout<Int32>.size)
        try requireZero(getsockopt(fd,SOL_SOCKET,SO_ERROR,&error,&size),"SO_ERROR")
        guard error == 0 else { throw ProbeError(operation:"connect completion",code:error) }
    }
    try requireZero(fcntl(fd,F_SETFL,old),"restore blocking mode")
}
func send(_ fd: Int32, _ bytes: [UInt8]) throws {
    let count = bytes.withUnsafeBytes { Darwin.write(fd,$0.baseAddress,bytes.count) }
    guard count == bytes.count else { throw ProbeError(operation:"payload send",code:count < 0 ? errno : EIO) }
}
func receive(_ fd: Int32, _ bytes: [UInt8], tcp:Bool) throws {
    var collected:[UInt8] = []
    // Bounded in the worst case by the four expected bytes times SO_RCVTIMEO.
    while collected.count < bytes.count {
        var buffer = [UInt8](repeating:0,count:tcp ? bytes.count-collected.count : bytes.count+1)
        let count = Darwin.read(fd,&buffer,buffer.count)
        guard count > 0 else { throw ProbeError(operation:"payload receive",code:count < 0 ? errno : ECONNRESET) }
        collected.append(contentsOf:buffer.prefix(count))
        if !tcp { break }
    }
    guard collected == bytes else { throw ProbeError(operation:"payload mismatch",code:EIO) }
}
func probe<T>(family:Int32,address original:T,tcp:Bool,bound:Bool) throws {
    let type = tcp ? SOCK_STREAM : SOCK_DGRAM
    let server = socket(family,type,0)
    guard server >= 0 else { throw ProbeError(operation:"server socket",code:errno) }
    defer { close(server) }
    let client = socket(family,type,0)
    guard client >= 0 else { throw ProbeError(operation:"client socket",code:errno) }
    defer { close(client) }
    try setTimeouts(server); try setTimeouts(client)
    var address = original
    try requireZero(withAddress(&address) { Darwin.bind(server,$0,$1) },"bind loopback")
    if tcp { try requireZero(listen(server,1),"listen") }
    try requireZero(withAddress(&address) {
        var length = $1
        return getsockname(server,$0,&length)
    },"get server address")
    if bound {
        var interface = if_nametoindex("lo0")
        guard interface != 0 else { throw ProbeError(operation:"lo0 interface missing",code:ENXIO) }
        try requireZero(setsockopt(client,family == AF_INET ? IPPROTO_IP : IPPROTO_IPV6,
                                   family == AF_INET ? IP_BOUND_IF : IPV6_BOUND_IF,&interface,4),"bind client to lo0")
    }
    try connectBounded(client,&address)
    var receiver: Int32 = server
    if tcp {
        try waitReady(server,Int16(POLLIN),"accept timeout")
        receiver = accept(server,nil,nil)
        guard receiver >= 0 else { throw ProbeError(operation:"accept",code:errno) }
    } else {
        // Connect only to the client of the same loopback test, enabling a
        // bidirectional UDP payload exchange without a public listener.
        var peer = original
        try requireZero(withAddress(&peer) {
            var length = $1
            return getsockname(client,$0,&length)
        },"get UDP peer")
        try connectBounded(server,&peer)
    }
    defer { if tcp { close(receiver) } }
    try setTimeouts(receiver)
    let request:[UInt8] = [65,84,86,80], reply:[UInt8] = [76,79,67,76]
    try send(client,request); try receive(receiver,request,tcp:tcp)
    try send(receiver,reply); try receive(client,reply,tcp:tcp)
}
var successes = 0, failures = 0, skipped = 0
func run<T>(_ family:Int32, _ address:T) {
    for tcp in [true,false] { for bound in [false,true] {
        let label = "\(family == AF_INET ? "IPv4" : "IPv6") \(tcp ? "TCP" : "UDP")\(bound ? " bound-lo0" : "")"
        do {
            try probe(family:family,address:address,tcp:tcp,bound:bound)
            successes += 1; print("PASS \(label)")
        } catch let error as ProbeError where family == AF_INET6 &&
            ((error.operation == "server socket" && (error.code == EAFNOSUPPORT || error.code == EPROTONOSUPPORT)) ||
             (error.operation == "bind loopback" && error.code == EADDRNOTAVAIL)) {
            skipped += 1; print("SKIP \(label): \(error)")
        } catch {
            failures += 1
            FileHandle.standardError.write(Data("FAIL \(label): \(error)\n".utf8))
        }
    } }
}
var v4 = sockaddr_in()
v4.sin_len = UInt8(MemoryLayout<sockaddr_in>.size); v4.sin_family = sa_family_t(AF_INET)
_ = "127.0.0.1".withCString { inet_pton(AF_INET,$0,&v4.sin_addr) }
run(AF_INET,v4)
var v6 = sockaddr_in6()
v6.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size); v6.sin6_family = sa_family_t(AF_INET6)
_ = "::1".withCString { inet_pton(AF_INET6,$0,&v6.sin6_addr) }
run(AF_INET6,v6)
print("Localhost: \(successes) passed, \(failures) failed, \(skipped) unsupported IPv6 cases; no network settings changed.")
exit(failures == 0 && successes >= 4 ? 0 : 1)
