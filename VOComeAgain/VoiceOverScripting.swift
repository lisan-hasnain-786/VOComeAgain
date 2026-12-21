import AppKit
import Carbon

/// The Apple event codes for "content of last phrase". They are read from
/// VoiceOver's own scripting dictionary, so they match the installed version.
struct LastPhraseCodes: Equatable {
    let lastPhrase: FourCharCode
    let content: FourCharCode

    init?(dictionary data: Data) {
        guard let xml = try? XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever]),
              let property = Self.first(xml, "//property[@name='last phrase']"),
              let lastPhrase = Self.code(property)
        else { return nil }
        let type = property.attribute(forName: "type")?.stringValue ?? ""
        let owner = "[@name='\(type)' or @extends='\(type)']"
        guard let content = (Self.first(xml, "//class\(owner)/property[@name='content']")
                             ?? Self.first(xml, "//class-extension\(owner)/property[@name='content']")
                             ?? Self.first(xml, "//property[@name='content']")).flatMap(Self.code)
        else { return nil }
        self.lastPhrase = lastPhrase
        self.content = content
    }

    private static func first(_ xml: XMLDocument, _ path: String) -> XMLElement? {
        (try? xml.nodes(forXPath: path))?.first as? XMLElement
    }

    private static func code(_ element: XMLElement) -> FourCharCode? {
        guard let text = element.attribute(forName: "code")?.stringValue else { return nil }
        if text.hasPrefix("0x") { return FourCharCode(text.dropFirst(2), radix: 16) }
        return fourCharCode(text)
    }
}

func fourCharCode(_ text: String) -> FourCharCode? {
    guard let bytes = text.data(using: .macOSRoman), bytes.count == 4 else { return nil }
    return bytes.reduce(0) { $0 << 8 | FourCharCode($1) }
}

/// Asks VoiceOver for its last phrase. Safe to use off the main thread.
struct VoiceOverScripting {
    static let bundleID = "com.apple.VoiceOver"

    struct Failure: Error { let status: Int }

    let pid: pid_t
    private let event: NSAppleEventDescriptor

    init?(app: NSRunningApplication) {
        guard let url = app.bundleURL, let data = Self.dictionary(at: url),
              let codes = LastPhraseCodes(dictionary: data) else { return nil }
        pid = app.processIdentifier
        event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kAECoreSuite), eventID: AEEventID(kAEGetData),
            targetDescriptor: NSAppleEventDescriptor(processIdentifier: pid),
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        let phrase = Self.property(codes.lastPhrase, of: .null())
        event.setParam(Self.property(codes.content, of: phrase), forKeyword: AEKeyword(keyDirectObject))
    }

    func lastPhrase() throws -> String {
        let reply: NSAppleEventDescriptor
        do {
            reply = try event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 1)
        } catch {
            throw Failure(status: (error as NSError).code)
        }
        if let status = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber))?.int32Value, status != 0 {
            throw Failure(status: Int(status))
        }
        return reply.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue ?? ""
    }

    /// Shows macOS's permission prompt the first time, and waits for the answer.
    static func askPermission(pid: pid_t) -> OSStatus {
        let target = NSAppleEventDescriptor(processIdentifier: pid)
        return withExtendedLifetime(target) {
            AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, true)
        }
    }

    private static func property(_ code: FourCharCode, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(NSAppleEventDescriptor(typeCode: cProperty), forKeyword: AEKeyword(keyAEDesiredClass))
        record.setDescriptor(NSAppleEventDescriptor(enumCode: OSType(formPropertyID)), forKeyword: AEKeyword(keyAEKeyForm))
        record.setDescriptor(NSAppleEventDescriptor(typeCode: code), forKeyword: AEKeyword(keyAEKeyData))
        record.setDescriptor(container, forKeyword: AEKeyword(keyAEContainer))
        return record.coerce(toDescriptorType: DescType(typeObjectSpecifier)) ?? record
    }

    private static func dictionary(at url: URL) -> Data? {
        var result: Unmanaged<CFData>?
        if OSACopyScriptingDefinitionFromURL(url as CFURL, 0, &result) == noErr, let result {
            return result.takeRetainedValue() as Data
        }
        guard let bundle = Bundle(url: url),
              let name = bundle.object(forInfoDictionaryKey: "OSAScriptingDefinition") as? String,
              let file = bundle.resourceURL?.appendingPathComponent(name) else { return nil }
        return try? Data(contentsOf: file)
    }
}
