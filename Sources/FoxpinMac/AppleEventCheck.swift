#if DEBUG
    import AppKit
    import FoxpinCore

    /// Exercises the actual event encoder, transport and decoder against our own process.
    /// The receiver describes two fictitious windows. It never evaluates JavaScript.
    @MainActor package final class AppleEventCheck: NSObject {
        private typealias Descriptor = NSAppleEventDescriptor
        private var count = 0
        private var errors = 0
        private static let code = ChromeEvents.code
        private nonisolated static let bounds = Box(-1040, -80, 980, 710)
        private nonisolated static let address =
            "http://localhost:3000/editeur?state=" + String(repeating: "a", count: 9000) + "&dossier=42"
        private nonisolated static let program = #"JSON.stringify({nom:"Éditeur · Foxpin"})"#
        private nonisolated static let answer = #"{"nom":"Éditeur · Foxpin"}"#

        package static func run() async throws {
            let manager = NSAppleEventManager.shared()
            let receiver = AppleEventCheck()
            let pairs = [("core", "getd"), ("CrSu", "ExJa")]
            for (group, id) in pairs {
                manager.setEventHandler(
                    receiver, andSelector: #selector(receive(_:reply:)),
                    forEventClass: code(group), andEventID: code(id))
            }
            defer {
                for (group, id) in pairs {
                    manager.removeEventHandler(forEventClass: code(group), andEventID: code(id))
                }
            }
            let failure: Reason? = await EventQueue().perform(fallback: Reason.busy, timeout: Reason.timeout) {
                deadline in
                do {
                    let events = ChromeEvents(loopbackDeadline: deadline)
                    let selected = try events.match(bounds)
                    guard selected.window == "104", selected.tab == "227",
                        selected.url == address,
                        try events.execute(program, tab: selected) == Data(answer.utf8)
                    else { return Reason.invalidResponse }
                    try selected.verify(against: events.current(selected.window))
                    return nil
                } catch { return error as? Reason ?? .unavailable }
            }
            guard failure == nil, receiver.errors == 0, receiver.count == 13 else {
                print("Apple Events internes · \(receiver.count) reçus, \(receiver.errors) non conformes")
                throw failure ?? Reason.invalidResponse
            }
            print(
                "Apple Events internes · 2 fenêtres synthétiques, onglet 227, 13 échanges typés · Chrome non sollicité")
        }

        @objc private func receive(_ event: Descriptor, reply: Descriptor) {
            count += 1
            let code = Self.code
            guard let object = event.paramDescriptor(forKeyword: code("----")), let result = response(event, object)
            else {
                errors += 1
                reply.setParam(Descriptor(int32: -1728), forKeyword: code("errn"))
                return
            }
            reply.setParam(result, forKeyword: code("----"))
        }

        private func response(_ event: Descriptor, _ object: Descriptor) -> Descriptor? {
            let code = Self.code
            func field(_ obj: Descriptor, _ key: String) -> Descriptor? {
                obj.coerce(toDescriptorType: code("reco"))?.forKeyword(code(key))
            }
            func isObject(_ obj: Descriptor, _ kind: String, _ form: String) -> Bool {
                obj.descriptorType == code("obj ") && field(obj, "want")?.typeCodeValue == code(kind)
                    && field(obj, "form")?.enumCodeValue == code(form)
            }
            func rectangle(_ coords: [Int16]) -> Descriptor? {
                Descriptor(descriptorType: code("qdrt"), data: coords.withUnsafeBytes { Data($0) })
            }
            func correctWindow(_ obj: Descriptor) -> Bool {
                isObject(obj, "cwin", "ID  ") && field(obj, "seld")?.stringValue == "104"
            }
            guard let from = field(object, "from"), let selector = field(object, "seld") else { return nil }
            if event.eventID == code("ExJa") {
                guard isObject(object, "CrTb", "ID  "), selector.stringValue == "227", correctWindow(from),
                    event.paramDescriptor(forKeyword: code("JvSc"))?.stringValue == Self.program
                else { return nil }
                return Descriptor(string: Self.answer)
            }
            guard isObject(object, "prop", "prop"), let expected = rectangle([-80, -1040, 630, -60]) else { return nil }
            let property = selector.typeCodeValue
            if isObject(from, "cwin", "indx"), let index = field(from, "seld") {
                if index.descriptorType == code("abso"), property == code("pbnd") {
                    let frames = Descriptor.list()
                    guard let other = rectangle([32, 100, 460, 620]) else { return nil }
                    frames.insert(other, at: 1)
                    frames.insert(expected, at: 2)
                    return frames
                }
                if index.int32Value == 2 && property == code("ID  ") { return Descriptor(string: "104") }
            }
            if correctWindow(from) {
                if property == code("mode") { return Descriptor(string: "normal") }
                if property == code("pbnd") { return expected }
            }
            if isObject(from, "prop", "prop"), field(from, "seld")?.typeCodeValue == code("acTa"),
                let window = field(from, "from"), correctWindow(window)
            {
                if property == code("ID  ") { return Descriptor(string: "227") }
                if property == code("URL ") { return Descriptor(string: Self.address) }
            }
            return nil
        }
    }
#endif
