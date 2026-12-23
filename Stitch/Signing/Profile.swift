import Foundation

/// Your details for filling forms. Stored only on this Mac, in the login Keychain.
struct Profile: Codable, Equatable, Sendable {
    struct Address: Codable, Equatable, Identifiable, Sendable {
        var id = UUID()
        var label = "Home"
        var street = ""
        var street2 = ""
        var city = ""
        var state = ""
        var zip = ""
        var country = ""

        var oneLine: String {
            [street, street2, city, [state, zip].filter { !$0.isEmpty }.joined(separator: " "), country]
                .filter { !$0.isEmpty }.joined(separator: ", ")
        }

        var isEmpty: Bool { [street, street2, city, state, zip, country].allSatisfy(\.isEmpty) }
    }

    /// One of your email addresses. The first in `emails` is the default.
    struct Email: Codable, Equatable, Identifiable, Sendable {
        var id = UUID()
        var label = "Personal"
        var address = ""

        var isEmpty: Bool { address.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    var firstName = ""
    var lastName = ""
    /// Your emails, default first: Fill My Info and ⌥⌘F use it unless a field names another one's label.
    var emails: [Email] = []
    var phone = ""
    var studentID = ""
    var dateOfBirth = ""
    var passportNumber = ""
    var driversLicense = ""
    var addresses: [Address] = []

    var fullName: String { [firstName, lastName].filter { !$0.isEmpty }.joined(separator: " ") }

    /// The addresses with something in them: what My Info shows and `index` counts in.
    var filledAddresses: [Address] { addresses.filter { !$0.isEmpty } }

    /// The filled address at `index`, kept in range (an address deleted while it was chosen leaves the last one
    /// chosen), so the panel's pills and Fill My Info always use the same one. Nil when there are none.
    func filledAddress(at index: Int?) -> Address? {
        let filled = filledAddresses
        guard let index, !filled.isEmpty else { return nil }
        return filled[min(max(index, 0), filled.count - 1)]
    }

    /// The emails with something in them, default first.
    var filledEmails: [Email] { emails.filter { !$0.isEmpty } }
    /// The default email ("" when none).
    var email: String { filledEmails.first?.address ?? "" }

    var isEmpty: Bool {
        [firstName, lastName, phone, studentID, dateOfBirth, passportNumber, driversLicense].allSatisfy(\.isEmpty)
            && emails.allSatisfy(\.isEmpty) && addresses.allSatisfy(\.isEmpty)
    }

    /// Moves that email to the top, making it the default.
    mutating func makeDefaultEmail(_ id: Email.ID) {
        guard let i = emails.firstIndex(where: { $0.id == id }), i > 0 else { return }
        emails.insert(emails.remove(at: i), at: 0)
    }

    /// The text for a profile item: address items from `address` (or the first address), the email from
    /// `email` (an index into `filledEmails`; the default when nil).
    func value(_ item: ProfileItem, address: Address? = nil, email emailIndex: Int? = nil) -> String {
        let a = address ?? filledAddresses.first ?? Address()
        switch item {
        case .fullName: return fullName
        case .firstName: return firstName
        case .lastName: return lastName
        case .email:
            let list = filledEmails
            if let emailIndex, list.indices.contains(emailIndex) { return list[emailIndex].address }
            return email
        case .phone: return phone
        case .studentID: return studentID
        case .dateOfBirth: return dateOfBirth
        case .passportNumber: return passportNumber
        case .driversLicense: return driversLicense
        case .street: return a.street
        case .street2: return a.street2
        case .city: return a.city
        case .state: return a.state
        case .zip: return a.zip
        case .country: return a.country
        case .fullAddress: return a.oneLine
        }
    }
}

enum ProfileItem: String, CaseIterable, Sendable {
    case fullName, firstName, lastName, email, phone, studentID, dateOfBirth, passportNumber, driversLicense
    case street, street2, city, state, zip, country, fullAddress

    var label: String {
        switch self {
        case .fullName: "Full Name"
        case .firstName: "First Name"
        case .lastName: "Last Name"
        case .email: "Email"
        case .phone: "Phone"
        case .studentID: "Student ID"
        case .dateOfBirth: "Date of Birth"
        case .passportNumber: "Passport No."
        case .driversLicense: "Driver's License"
        case .street: "Street"
        case .street2: "Apt / Suite"
        case .city: "City"
        case .state: "State"
        case .zip: "ZIP"
        case .country: "Country"
        case .fullAddress: "Full Address"
        }
    }

    var isAddress: Bool {
        switch self {
        case .street, .street2, .city, .state, .zip, .country, .fullAddress: true
        default: false
        }
    }
}

// Fields missing from older saves (or added later) fall back to their defaults instead of failing the
// whole decode, so a Stitch update never makes your saved details unreadable.
extension Profile {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        firstName = try c.lenient(.firstName, "")
        lastName = try c.lenient(.lastName, "")
        emails = try c.lenient(.emails, [])
        if emails.isEmpty {
            // Saved before Stitch kept several emails: one `email` string becomes the default.
            let legacy = try decoder.container(keyedBy: LegacyKeys.self)
            let old = try legacy.lenient(.email, "")
            if !old.isEmpty { emails = [Email(address: old)] }
        }
        phone = try c.lenient(.phone, "")
        studentID = try c.lenient(.studentID, "")
        dateOfBirth = try c.lenient(.dateOfBirth, "")
        passportNumber = try c.lenient(.passportNumber, "")
        driversLicense = try c.lenient(.driversLicense, "")
        addresses = try c.lenient(.addresses, [])
    }

    private enum LegacyKeys: String, CodingKey { case email }
}

extension Profile.Email {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.lenient(.id, UUID())
        label = try c.lenient(.label, "Personal")
        address = try c.lenient(.address, "")
    }
}

extension Profile.Address {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.lenient(.id, UUID())
        label = try c.lenient(.label, "Home")
        street = try c.lenient(.street, "")
        street2 = try c.lenient(.street2, "")
        city = try c.lenient(.city, "")
        state = try c.lenient(.state, "")
        zip = try c.lenient(.zip, "")
        country = try c.lenient(.country, "")
    }
}

extension KeyedDecodingContainer {
    /// The value for `key`, or `fallback` when it's absent or null. A present value of the wrong type still throws.
    func lenient<T: Decodable>(_ key: Key, _ fallback: @autoclosure () -> T) throws -> T {
        try decodeIfPresent(T.self, forKey: key) ?? fallback()
    }
}
