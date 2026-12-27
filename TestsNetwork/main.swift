import Foundation

var checks = 0
func check(_ value:Bool,_ message:String) { guard value else { fatalError(message) }; checks += 1 }
let entered = DispatchSemaphore(value:0), release = DispatchSemaphore(value:0)
var count = 0
let observer = NetworkObserver(sampling:{
    check(!Thread.isMainThread,"Native network reads must not occupy the main thread")
    count += 1
    if count == 1 {
        entered.signal()
        guard release.wait(timeout:.now()+5) == .success else { fatalError("Blocked read timed out") }
    }
    return NetworkObservation(available:true,interface:"en0",ssid:count == 1 ? "home" : "external",gateway:"192.168.1.1",sampledAt:Date(),sampledContinuouslyAt:ContinuousTime.now())
},monitoring:false)
var results: [NetworkObservation] = []
observer.changed = { value in
    check(Thread.isMainThread,"Network callback must return on the main thread")
    results.append(value)
}
observer.report()
guard entered.wait(timeout:.now()+5) == .success else { fatalError("Read did not start") }
let began = ContinuousTime.now()
for _ in 0..<1000 { observer.report(); _ = observer.snapshot() }
check(ContinuousTime.now()-began < 0.2,"A slow native Wi-Fi read blocked UI snapshots")
check(!observer.snapshot().available,"Unfinished native read published a fabricated home")
release.signal()
let deadline = Date().addingTimeInterval(5)
while results.count < 2 && Date() < deadline { RunLoop.current.run(until:Date().addingTimeInterval(0.01)) }
check(results.map(\.ssid) == ["home","external"],"Pending native reads were not coalesced into one newest read")
let timestamp = observer.snapshot().sampledContinuouslyAt
for _ in 0..<1000 { _ = observer.snapshot() }
check(observer.snapshot().sampledContinuouslyAt == timestamp,"UI snapshot reads renewed the trusted network lease")
let stale = NetworkObserver(sampling:{ NetworkObservation(available:true,interface:"en0",ssid:"home",gateway:"192.168.1.1",sampledAt:Date().addingTimeInterval(-60),sampledContinuouslyAt:ContinuousTime.now()-60) },monitoring:false)
var staleDelivered = false
stale.changed = { value in staleDelivered = true; check(value.ssid == nil,"Expired native sample reached callbacks as trusted home") }
stale.report()
while !staleDelivered && Date() < deadline { RunLoop.current.run(until:Date().addingTimeInterval(0.01)) }
check(staleDelivered && stale.snapshot().ssid == nil,"A stale cached SSID was presented as fresh")
// First publish a trusted home. Block the next native read as if the OS was
// slow while the Wi-Fi changes to another SSID on the same subnet. Explicit
// physical invalidation immediately revokes the home lease; timer refreshes
// alone above never do. Only the sample started after the event may publish.
let transitionEntered = DispatchSemaphore(value:0), transitionRelease = DispatchSemaphore(value:0)
var transitionReads = 0
let transition = NetworkObserver(sampling:{
    transitionReads += 1
    let sampledAt = Date(), continuous = ContinuousTime.now()
    if transitionReads == 2 {
        transitionEntered.signal()
        guard transitionRelease.wait(timeout:.now()+5) == .success else { fatalError("Transition read timed out") }
    }
    return NetworkObservation(available:true,interface:"en0",ssid:transitionReads <= 2 ? "home" : "new-network",gateway:"192.168.1.1",sampledAt:sampledAt,sampledContinuouslyAt:continuous)
},monitoring:false)
var transitions: [NetworkObservation] = []
transition.changed = { transitions.append($0) }
transition.report()
let homeDeadline = Date().addingTimeInterval(5)
while transitions.isEmpty && Date() < homeDeadline { RunLoop.current.run(until:Date().addingTimeInterval(0.01)) }
check(transitions.map(\.ssid) == ["home"],"Initial home was not sampled")
transition.report()
guard transitionEntered.wait(timeout:.now()+5) == .success else { fatalError("Transition sample did not start") }
transition.networkChanged()
check(transitions.count == 2 && !transitions[1].available && transitions[1].invalidatesSSIDTrust == true && transition.snapshot().ssid == nil,"Physical change did not invalidate confirmed home immediately")
for _ in 0..<1000 { transition.report() }
transitionRelease.signal()
let transitionDeadline = Date().addingTimeInterval(5)
while transitions.count < 3 && Date() < transitionDeadline { RunLoop.current.run(until:Date().addingTimeInterval(0.01)) }
check(transitions.map(\.ssid) == ["home",nil,"new-network"],"An obsolete home sample was published or the resample starved")
check(transitions[2].sampledContinuouslyAt! >= transitions[1].sampledContinuouslyAt!,"New sample was stamped before physical invalidation")
print("\(checks) network observer checks passed: nonblocking and coalesced reports, expired samples, same-subnet transitions and trust invalidation")
