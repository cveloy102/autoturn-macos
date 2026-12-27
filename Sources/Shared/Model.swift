import Foundation
import Darwin

// Unlike wall time or systemUptime, this clock includes time spent asleep and
// cannot move backwards when macOS synchronizes its date after waking.
enum ContinuousTime {
    private static let scale: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return Double(info.numer) / Double(info.denom) / 1_000_000_000
    }()
    static func now() -> TimeInterval { Double(mach_continuous_time()) * scale }
}

enum AppError: Error, LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { return text }; return nil }
}

enum Mode: String, Codable, CaseIterable { case auto, on, off }
enum Phase: String, Codable { case setup, home, connecting, connected, waiting, recovering, off, error }

struct Profile: Codable, Equatable {
    var id: String = UUID().uuidString
    var name: String
    var addresses: [String]
    var dns: [String]
    var mtu: Int
    var interface: [String: String]
    var peer: [String: String]
    var endpointHost: String
    var endpointPort: Int
    var resolvedIP: String?

    static func parse(_ text: String, name: String) throws -> Profile {
        guard text.utf8.count <= 128 * 1024 else { throw AppError.message("Конфигурация слишком большая") }
        var section = "", fields: [String: [String: String]] = [:]
        let interfaceKeys: Set<String> = ["privatekey", "address", "dns", "mtu", "listenport", "jc", "jmin", "jmax", "s1", "s2", "s3", "s4", "h1", "h2", "h3", "h4", "i1", "i2", "i3", "i4", "i5", "headerprotectionkey", "contentpaddingaddition", "rekeyaftertime", "rekeytimeout", "rejectaftertime", "keepalivetimeout", "maxhandshakeattempts", "randomtrailers", "disablecookies"]
        let peerKeys: Set<String> = ["publickey", "presharedkey", "endpoint", "allowedips", "persistentkeepalive"]
        for raw in text.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") { continue }
            if let comment = line.range(of: " #") { line = String(line[..<comment.lowerBound]).trimmingCharacters(in: .whitespaces) }
            if line.hasPrefix("[") {
                guard ["[Interface]", "[Peer]"].contains(line), fields[line] == nil else { throw AppError.message("Нужны одна секция Interface и один Peer") }
                section = line; fields[section] = [:]; continue
            }
            guard !section.isEmpty, let equal = line.firstIndex(of: "=") else { throw AppError.message("Некорректная строка конфигурации") }
            let key = String(line[..<equal]).trimmingCharacters(in: .whitespaces).lowercased()
            let value = String(line[line.index(after: equal)...]).trimmingCharacters(in: .whitespaces)
            guard (section == "[Interface]" ? interfaceKeys : peerKeys).contains(key) else { throw AppError.message("Параметр \(key) пока не поддерживается. Конфигурация не импортирована.") }
            guard fields[section]?[key] == nil, !value.isEmpty, !value.contains("\0"), value.utf8.count < 16384 else { throw AppError.message("Некорректный или повторный параметр \(key)") }
            fields[section]?[key] = value
        }
        guard var iface = fields["[Interface]"], var peer = fields["[Peer]"] else { throw AppError.message("Нет Interface или Peer") }
        for (key, value) in [("privatekey", iface["privatekey"]), ("publickey", peer["publickey"])] {
            guard let value = value, let data = Data(base64Encoded: value), data.count == 32 else { throw AppError.message("Некорректный \(key)") }
        }
        if let key = peer["presharedkey"], Data(base64Encoded: key)?.count != 32 { throw AppError.message("Некорректный PresharedKey") }
        if let key = iface["headerprotectionkey"], Data(base64Encoded: key)?.count != 32 { throw AppError.message("Некорректный HeaderProtectionKey") }
        let addresses = list(iface.removeValue(forKey: "address") ?? "")
        guard !addresses.isEmpty, addresses.allSatisfy(validCIDR) else { throw AppError.message("Некорректный Address") }
        let dns = list(iface.removeValue(forKey: "dns") ?? "")
        guard !dns.isEmpty, dns.allSatisfy(isIP) else { throw AppError.message("Укажи IP-адрес DNS в конфигурации") }
        let mtuText = iface.removeValue(forKey: "mtu") ?? "1280"
        guard let mtu = Int(mtuText), (1280...1500).contains(mtu) else { throw AppError.message("MTU должен быть от 1280 до 1500") }
        guard let endpoint = peer.removeValue(forKey: "endpoint"), let colon = endpoint.lastIndex(of: ":"), let port = Int(endpoint[endpoint.index(after: colon)...]), (1...65535).contains(port) else { throw AppError.message("Некорректный Endpoint") }
        var host = String(endpoint[..<colon])
        if host.hasPrefix("[") && host.hasSuffix("]") {
            host.removeFirst(); host.removeLast()
            guard host.contains(":"), isIP(host) else { throw AppError.message("Некорректный IPv6 адрес сервера") }
            throw AppError.message("IPv6-адрес VPN-сервера (Endpoint) пока не поддерживается. Укажите IPv4 или имя сервера с IPv4-адресом.")
        } else {
            guard !host.contains(":"), validEndpointHost(host) else { throw AppError.message("Некорректный адрес сервера") }
        }
        guard !Profile.isRoutingFakeIP(host) else { throw AppError.message("Endpoint использует служебную сеть AutoTurn вместо адреса VPN-сервера") }
        let allowed = list(peer.removeValue(forKey: "allowedips") ?? "")
        guard !allowed.isEmpty, allowed.allSatisfy(validCIDR) else { throw AppError.message("Некорректный AllowedIPs") }
        // AutoTurn requires a full-tunnel peer; selection is made by AutoTurn's
        // routing rules, not by broadening a restricted peer behind the user's
        // back. IPv4-only profiles remain valid: unused IPv6 stays blocked
        // outside the tunnel and is not added to AllowedIPs implicitly.
        let coversIPv4 = allowed.contains("0.0.0.0/0") || (allowed.contains("0.0.0.0/1") && allowed.contains("128.0.0.0/1"))
        let coversIPv6 = allowed.contains("::/0") || (allowed.contains("::/1") && allowed.contains("8000::/1"))
        let needsIPv6 = addresses.contains { $0.contains(":") } || allowed.contains { $0.contains(":") }
        guard coversIPv4, !needsIPv6 || coversIPv6 else {
            throw AppError.message("AutoTurn не меняет ограничения AllowedIPs. Нужен профиль полного туннеля: 0.0.0.0/0 для IPv4 и ::/0 при использовании IPv6. Выборочную маршрутизацию настройте в AutoTurn.")
        }
        peer["allowedips"] = coversIPv6 ? "0.0.0.0/0, ::/0" : "0.0.0.0/0"
        for key in ["listenport", "jc", "jmin", "jmax", "s1", "s2", "s3", "s4"] {
            if let value = iface[key] { guard let n = UInt32(value), !key.hasPrefix("s") || n <= 65535, key != "listenport" || n <= 65535 else { throw AppError.message("Некорректный \(key)") } }
        }
        for key in ["h1", "h2", "h3", "h4", "contentpaddingaddition", "rekeyaftertime", "rekeytimeout", "rejectaftertime", "keepalivetimeout", "maxhandshakeattempts"] {
            if let value = iface[key] { let parts = value.components(separatedBy: "-"); guard (1...2).contains(parts.count), parts.allSatisfy({ UInt32($0) != nil }), parts.count == 1 || UInt32(parts[0])! <= UInt32(parts[1])! else { throw AppError.message("Некорректный диапазон \(key)") } }
        }
        // Configuration files use on/off; the Go engine's UAPI expects canonical booleans.
        for key in ["randomtrailers", "disablecookies"] {
            guard let value = iface[key] else { continue }
            switch value.lowercased() {
            case "on", "yes", "true", "t", "1": iface[key] = "true"
            case "off", "no", "false", "f", "0": iface[key] = "false"
            default: throw AppError.message("Некорректный \(key): нужны on/off, yes/no, true/false или 1/0")
            }
        }
        if let value = peer["persistentkeepalive"] { let parts = value.components(separatedBy:"-"); guard (1...2).contains(parts.count), parts.allSatisfy({UInt32($0) != nil}), parts.count == 1 || UInt32(parts[0])! <= UInt32(parts[1])! else { throw AppError.message("Некорректный PersistentKeepalive") } }
        if let low = iface["jmin"], let high = iface["jmax"], UInt32(low)! > UInt32(high)! { throw AppError.message("Jmin больше Jmax") }
        let cleanName = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
        return Profile(name: cleanName.isEmpty ? "AmneziaWG" : cleanName, addresses: addresses, dns: dns, mtu: mtu, interface: iface, peer: peer, endpointHost: host, endpointPort: port, resolvedIP: isIP(host) ? host : nil)
    }

    var hasIPv6: Bool { addresses.contains { $0.contains(":") } }
    func validated() throws -> Profile {
        let host = endpointHost.contains(":") ? "[\(endpointHost)]" : endpointHost
        var lines = ["[Interface]", "Address=\(addresses.joined(separator: ","))", "DNS=\(dns.joined(separator: ","))", "MTU=\(mtu)"]
        for key in interface.keys.sorted() { lines.append("\(key)=\(interface[key]!)") }
        lines += ["[Peer]", "Endpoint=\(host):\(endpointPort)"]
        for key in peer.keys.sorted() { lines.append("\(key)=\(peer[key]!)") }
        guard lines.allSatisfy({ !$0.contains("\n") && !$0.contains("\r") }), UUID(uuidString: id) != nil else { throw AppError.message("Некорректные данные профиля") }
        var copy = try Profile.parse(lines.joined(separator: "\n"), name: name); copy.id = id
        if let ip = resolvedIP { guard Profile.isIP(ip) else { throw AppError.message("Некорректный IP сервера") }; copy.resolvedIP = ip }
        return copy
    }
    func uapi(ip: String) throws -> String {
        guard Profile.isIP(ip), !Profile.isRoutingFakeIP(ip) else { throw AppError.message("Вместо адреса VPN-сервера получен служебный адрес маршрутизатора AutoTurn") }
        let mapping = ["privatekey":"private_key", "listenport":"listen_port", "headerprotectionkey":"header_protection_key", "contentpaddingaddition":"content_padding_addition", "rekeyaftertime":"rekey_after_time", "rekeytimeout":"rekey_timeout", "rejectaftertime":"reject_after_time", "keepalivetimeout":"keepalive_timeout", "maxhandshakeattempts":"max_handshake_attempts", "randomtrailers":"random_trailers", "disablecookies":"disable_cookies"]
        var lines = ["set=1"]
        for key in interface.keys.sorted() {
            let value = interface[key]!
            lines.append("\(mapping[key] ?? key)=\(["privatekey", "headerprotectionkey"].contains(key) ? hexKey(value) : value)")
        }
        lines += ["replace_peers=true", "public_key=\(hexKey(peer["publickey"]!))"]
        if let key = peer["presharedkey"] { lines.append("preshared_key=\(hexKey(key))") }
        let allowed = Self.list(peer["allowedips"] ?? "")
        guard allowed == ["0.0.0.0/0"] || allowed == ["0.0.0.0/0", "::/0"] else { throw AppError.message("Неподдерживаемые AllowedIPs; требуется проверка профиля") }
        lines += ["endpoint=\(ip.contains(":") ? "[\(ip)]" : ip):\(endpointPort)", "replace_allowed_ips=true"]
        lines += allowed.map { "allowed_ip=\($0)" }
        lines.append("persistent_keepalive_interval=\(peer["persistentkeepalive"] ?? "25")")
        return lines.joined(separator: "\n") + "\n\n"
    }
    private func hexKey(_ value: String) -> String { Data(base64Encoded: value)!.map { String(format:"%02x", $0) }.joined() }
    static func list(_ text: String) -> [String] { text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } }
    static func isIP(_ text: String) -> Bool {
        guard !text.utf8.contains(0) else { return false }
        var a = in_addr(), b = in6_addr()
        return text.withCString { inet_pton(AF_INET, $0, &a) == 1 || inet_pton(AF_INET6, $0, &b) == 1 }
    }
    static func isRoutingFakeIP(_ text: String) -> Bool {
        guard isIP(text) else { return false }
        var address = in_addr()
        if text.withCString({ inet_pton(AF_INET,$0,&address) }) == 1 {
            let number = UInt32(bigEndian:address.s_addr)
            return number & 0xfffe0000 == 0xc6120000 // 198.18.0.0/15
        }
        var address6 = in6_addr()
        guard text.withCString({ inet_pton(AF_INET6,$0,&address6) }) == 1 else { return false }
        return withUnsafeBytes(of:&address6) { $0[0] == 0xfc && $0[1] == 0 && ($0[2] & 0xc0) == 0 } // fc00::/18
    }
    static func validEndpointHost(_ text: String) -> Bool {
        if isIP(text) { return true }
        guard !text.isEmpty, text.utf8.count <= 253, !text.allSatisfy({ $0.isNumber || $0 == "." }) else { return false }
        let name = text.hasSuffix(".") ? String(text.dropLast()) : text
        return name.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
            !label.isEmpty && label.utf8.count <= 63 && label.first != "-" && label.last != "-" && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
    }
    static func validCIDR(_ text: String) -> Bool {
        let p = text.split(separator: "/", omittingEmptySubsequences: false)
        guard p.count == 2, isIP(String(p[0])), !p[1].isEmpty, p[1].allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(p[1]) else { return false }
        return (0...(p[0].contains(":") ? 128 : 32)).contains(n)
    }
}

struct Settings: Codable {
    var mode: Mode = .auto
    var homeSSIDs: [String] = []
    var profiles: [Profile] = []
    var selectedID: String?
    var primaryID: String?
    var launchAtLogin: Bool = false
    var routing = RoutingSettings()
    var dns = DNSSettings()
    init() {}
    var primaryProfileID: String? { profiles.first(where:{ $0.id == primaryID })?.id ?? profiles.first(where:{ $0.id == selectedID })?.id ?? profiles.first?.id }
    var connectionOrder: [Profile] {
        guard let primary = profiles.first(where:{ $0.id == primaryProfileID }) else { return profiles }
        return [primary] + profiles.filter { $0.id != primary.id }
    }
    enum CodingKeys: String, CodingKey { case mode, homeSSIDs, profiles, selectedID, primaryID, launchAtLogin, routing, dns }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        mode = try c.decodeIfPresent(Mode.self,forKey:.mode) ?? .auto
        homeSSIDs = try c.decodeIfPresent([String].self,forKey:.homeSSIDs) ?? []
        profiles = try c.decodeIfPresent([Profile].self,forKey:.profiles) ?? []
        selectedID = try c.decodeIfPresent(String.self,forKey:.selectedID)
        primaryID = try c.decodeIfPresent(String.self,forKey:.primaryID) ?? selectedID ?? profiles.first?.id
        launchAtLogin = try c.decodeIfPresent(Bool.self,forKey:.launchAtLogin) ?? false
        routing = try c.decodeIfPresent(RoutingSettings.self,forKey:.routing) ?? RoutingSettings()
        dns = try c.decodeIfPresent(DNSSettings.self,forKey:.dns) ?? DNSSettings()
    }
}
struct NetworkObservation: Codable {
    var available: Bool
    var interface: String?
    var ssid: String?
    var gateway: String?
    // Optional for compatibility with older installed apps. Never renew a lease
    // merely because an old observation finally reached the helper queue.
    var sampledAt: Date? = nil
    var sampledContinuouslyAt: TimeInterval? = nil
    // Distinguishes an explicit Wi-Fi change/wake from routine observation.
    // The local client preserves this revocation across mailbox coalescing.
    var invalidatesSSIDTrust: Bool? = nil
}
struct ServiceStatus: Codable {
    var routingProtocol: Int? = 2
    var dnsProtocol: Int? = 1
    var dnsMessage: String? = nil
    var serviceInstance: String? = nil
    var phase: Phase = .setup
    var mode: Mode = .auto
    var profileID: String?
    var profileName: String?
    var network: String = "Сеть не определена"
    var message: String = "Импортируй профиль и установи службу"
    var guardActive: Bool = false
    // Confirmed by the active helper, not the desired app preferences.
    // Missing in older helper responses and nil when application is uncertain.
    var routingMode: RoutingMode?
    var guardPersistenceError: String? = nil
    var verifiedAt: Date?
    var events: [String] = []
    var eventLogError: String?
    var tunnel: String?
}
struct RPCRequest: Codable { var command: String; var settings: Settings?; var network: NetworkObservation? }
struct RPCResponse: Codable { var ok: Bool; var status: ServiceStatus; var error: String? }

// Pure decisions are tested independently from root networking code.
struct Policy {
    static func wantsVPN(mode: Mode, network: NetworkObservation, homes: [String]) -> Bool {
        if mode == .off { return false }
        if mode == .on { return true }
        return !(network.available && isHome(network.ssid,homes:homes))
    }
    // Wi-Fi names are identifiers, not natural-language strings. Swift's
    // canonical Unicode equivalence must not trust a different SSID byte sequence.
    static func sameSSID(_ lhs: String?, _ rhs: String?) -> Bool {
        switch (lhs,rhs) {
        case (nil,nil): return true
        case (let left?,let right?): return left.utf8.elementsEqual(right.utf8)
        default: return false
        }
    }
    static func isHome(_ ssid: String?, homes: [String]) -> Bool {
        guard let ssid = ssid else { return false }
        return homes.contains { sameSSID($0,ssid) }
    }
    static func next(index: Int, count: Int) -> Int { count > 0 ? (index + 1) % count : 0 }
    static func retryDelay(round: Int) -> TimeInterval { min(120, 30 * pow(2, Double(min(round, 2)))) }
}
