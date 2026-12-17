import Foundation

/// What Hestia tells Home Assistant about itself when it registers.
public struct HADeviceInfo: Equatable, Sendable {
    /// Random, made once per iPad and kept in the Keychain, so registering
    /// again (after Sign Out, or after HA deleted the device) updates the same
    /// device in HA instead of adding a second one.
    public var deviceID: String
    public var appVersion: String
    public var osVersion: String
    public var model: String
    /// Also names the notify service: `notify.mobile_app_hestia`.
    public var deviceName: String
    /// Every Hestia registers as "Hestia".
    public static let defaultName = "Hestia"

    public init(deviceID: String, appVersion: String, osVersion: String, model: String, deviceName: String = defaultName) {
        self.deviceID = deviceID
        self.appVersion = appVersion
        self.osVersion = osVersion
        self.model = model
        self.deviceName = deviceName
    }

    /// The action an automation calls to send the panel a message (#90),
    /// `notify.mobile_app_` and the device name as Home Assistant slugs it.
    /// Only for a name in Latin letters, as Hestia's is: HA transliterates
    /// others.
    public var notifyAction: String { Self.notifyAction(deviceName: deviceName) }

    public static func notifyAction(deviceName: String) -> String {
        var slug = ""
        for character in deviceName.lowercased() {
            if character.isASCII, character.isLetter || character.isNumber {
                slug.append(character)
            } else if !slug.hasSuffix("_") {
                slug.append("_")
            }
        }
        while slug.hasSuffix("_") { slug.removeLast() }
        while slug.hasPrefix("_") { slug.removeFirst() }
        return "notify.mobile_app_" + slug
    }
}

/// A mobile_app registration: the webhook Hestia reports through. The webhook
/// ID works without a token, so it is a secret (Keychain only, never logged).
public struct HARegistration: Codable, Equatable, Sendable {
    /// The server it was made with; another server needs its own.
    public var server: HAServer
    public var webhookID: String

    public init(server: HAServer, webhookID: String) {
        self.server = server
        self.webhookID = webhookID
    }
}

public protocol HARegistrationStore: Sendable {
    func load() throws -> HARegistration?
    func save(_ registration: HARegistration) throws
    func clear() throws
}

/// Home Assistant's native app API: registration and webhook messages.
/// https://developers.home-assistant.io/docs/api/native-app-integration
///
/// Hestia doesn't encrypt webhook payloads (`supports_encryption: false`):
/// HA's encryption is libsodium's secretbox, which Apple's frameworks don't
/// offer, and the webhook goes to the same address as the OAuth tokens,
/// which HTTPS protects or the home network keeps local (`HAServer`).
public enum HAMobileApp {
    public static let appID = "io.github.tarakanof.hestia"
    public static let registrationPath = "/api/mobile_app/registrations"

    /// The body of `POST /api/mobile_app/registrations`. `localPush` adds
    /// `push_websocket_channel`, which gives the panel a notify service.
    public static func registrationBody(_ info: HADeviceInfo, localPush: Bool = false) -> JSONValue {
        var body: [String: JSONValue] = [
            "device_id": .string(info.deviceID),
            "app_id": .string(appID),
            "app_name": "Hestia",
            "app_version": .string(info.appVersion),
            "device_name": .string(info.deviceName),
            "manufacturer": "Apple",
            "model": .string(info.model),
            "os_name": "iPadOS",
            "os_version": .string(info.osVersion),
            "supports_encryption": false,
        ]
        if localPush { body["app_data"] = ["push_websocket_channel": true] }
        return .object(body)
    }

    /// The `update_registration` webhook message: keeps the versions current.
    public static func updateRegistration(_ info: HADeviceInfo, localPush: Bool = false) -> JSONValue {
        var data: [String: JSONValue] = [
            "app_version": .string(info.appVersion),
            "device_name": .string(info.deviceName),
            "manufacturer": "Apple",
            "model": .string(info.model),
            "os_version": .string(info.osVersion),
        ]
        if localPush { data["app_data"] = ["push_websocket_channel": true] }
        return message("update_registration", .object(data))
    }

    /// Reads the registration answer; anything off the documented shape fails
    /// closed. A `secret` means HA expects encrypted payloads, which Hestia
    /// can't send, so that fails too.
    public static func registration(from data: Data, response: HTTPURLResponse, server: HAServer) throws -> HARegistration {
        switch response.statusCode {
        case 200, 201: break
        case 401, 403: throw HAMobileAppError.refused
        case 404: throw HAMobileAppError.notLoaded
        default: throw HAMobileAppError.server(response.statusCode)
        }
        guard let answer = JSONValue(data: data),
              let webhookID = answer["webhook_id"]?.string, isWebhookID(webhookID)
        else { throw HAMobileAppError.malformedResponse }
        switch answer["secret"] {
        case nil, .null?: break
        default: throw HAMobileAppError.malformedResponse
        }
        return HARegistration(server: server, webhookID: webhookID)
    }

    /// `POST /api/webhook/<id>` on the server Hestia signed in to. The
    /// Cloudhook and remote UI addresses HA may also return are left unused: the
    /// panel stays on the home network, where the docs advise a direct
    /// connection, and its data then never goes through the cloud.
    public static func webhookRequest(_ registration: HARegistration, _ message: JSONValue) -> URLRequest {
        var request = URLRequest(url: registration.server.url(path: "/api/webhook/\(registration.webhookID)"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = message.data
        return request
    }

    public static func message(_ type: String, _ data: JSONValue? = nil) -> JSONValue {
        var fields: [String: JSONValue] = ["type": .string(type)]
        if let data { fields["data"] = data }
        return .object(fields)
    }

    /// A webhook ID goes into a URL path: letters, digits, `-` and `_` only.
    static func isWebhookID(_ text: String) -> Bool {
        !text.isEmpty && text.count <= 128
            && text.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_") }
    }
}

public enum HAMobileAppError: Error, Equatable, Sendable {
    /// HA deleted the registration (410): register again.
    case gone
    /// The mobile_app integration isn't loaded (404).
    case notLoaded
    /// HA refused the token or the user (401, 403).
    case refused
    case server(Int)
    case malformedResponse
    /// The registration couldn't be kept in the Keychain.
    case storage
}
