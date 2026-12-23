import CoreGraphics
import Foundation

/// Matches a form field's name (or its tooltip) to an item of your profile: "First Name", "fname",
/// "Applicant Email", "Phone #", "DOB", "USC ID", "Zip"… Fields about someone else (emergency contact,
/// parent, employer, reference) are never matched.
enum AutoFill {
    /// What a field's name (or tooltip) says: one of your details, a field that must stay out of Fill My
    /// Info (someone else's, or about a document rather than its number), or nothing either way.
    enum Verdict: Equatable, Sendable {
        case item(ProfileItem)
        case excluded
        case noMatch

        var item: ProfileItem? {
            if case .item(let item) = self { return item }
            return nil
        }
    }

    static func match(_ fieldName: String) -> ProfileItem? { verdict(fieldName).item }

    /// Words naming someone other than you: a field or initials box with one of them isn't yours.
    static let otherPeople = ["emergency", "parent", "guardian", "mother", "father", "spouse", "employer", "company",
                              "reference", "supervisor", "contact2", "beneficiary", "physician", "doctor", "insurance",
                              "witness", "landlord", "manager", "agent", "recipient",
                              // Matched inside the joined words, so only ones that can't hide in other words
                              // ("son" would match "person" and "reason").
                              "child", "dependent", "daughter", "sibling", "attorney", "lawyer", "notary",
                              "dentist", "veterinar"]

    static func verdict(_ fieldName: String) -> Verdict {
        let words = tokens(fieldName)
        guard !words.isEmpty else { return .noMatch }
        let joined = words.joined()
        let set = Set(words)
        func has(_ w: String) -> Bool { set.contains(w) }
        func hasAny(_ ws: [String]) -> Bool { ws.contains(where: has) }
        func contains(_ s: String) -> Bool { joined.contains(s) }

        if otherPeople.contains(where: { joined.contains($0) }) { return .excluded }

        // ID numbers. Fields about the document rather than its number (expiry, country or state of issue,
        // class) are left alone. A bare "License Number" may be a professional license, so it needs "driver".
        if contains("passport") {
            let aboutIt = ["expir", "issu", "country", "date", "place", "nationality", "valid", "photo", "type"]
            return aboutIt.contains(where: contains) ? .excluded : .item(.passportNumber)
        }
        if (contains("licen") && (contains("driver") || has("dl"))) || hasAny(["dl", "dln", "dlnumber", "dlno"])
            || (contains("driver") && hasAny(["id", "number", "no"])) {
            let aboutIt = ["expir", "issu", "class", "date", "valid", "state", "restriction", "endorse", "country"]
            return aboutIt.contains(where: contains) ? .excluded : .item(.driversLicense)
        }

        // Word by word: joined, "home mailing" reads "…email…". One run-together word ("homemailingaddress")
        // with "emailing" in it is a mailing address too.
        if words.contains(where: { $0.contains("email") && !$0.contains("emailing") }) || (has("e") && has("mail")) {
            return .item(.email)
        }
        if hasAny(["phone", "tel", "telephone", "mobile", "cell", "cellphone"]) || contains("phone") { return .item(.phone) }
        if has("dob") { return .item(.dateOfBirth) }
        if contains("birth") {
            // Where you were born, or the name you were born with, isn't your date of birth, and your city or
            // country now isn't the one you were born in.
            let notTheDate = ["place", "city", "country", "town", "state", "province", "county", "nation", "name",
                              "certificate", "registration"]
            return notTheDate.contains(where: contains) ? .excluded : .item(.dateOfBirth)
        }
        if contains("studentid") || contains("studentnumber") || contains("studentno") || joined == "uscid"
            || contains("uscid") || (has("student") && hasAny(["id", "number", "no"])) || joined == "sid" {
            return .item(.studentID)
        }

        let zip = hasAny(["zip", "zipcode", "postcode", "postal"]) || contains("zipcode") || contains("postalcode")
        // One box for "City, State, ZIP": none of the single items fits it.
        if zip, has("city") || has("town"), has("state") || has("province") { return .excluded }
        if zip { return .item(.zip) }
        if has("city") || has("town") { return .item(.city) }
        if (has("state") || has("province")) && !contains("statement") { return .item(.state) }
        if has("country") { return .item(.country) }
        let notAPlace = ["price", "cost", "amount", "qty", "quantity", "measure", "rate", "total"]
        if contains("address2") || contains("addressline2") || hasAny(["apt", "apartment", "suite"])
            || (has("unit") && !hasAny(notAPlace)) {
            return .item(.street2)
        }
        if contains("street") || contains("address1") || contains("addressline1") || has("addr") || has("address") {
            return .item(.street)
        }

        // One field for both names: "First and Last Name" takes your full name; "Name (Last, First, MI)" wants
        // them the other way round, so it's left for you.
        let first = words.firstIndex { $0 == "first" || $0 == "firstname" || $0 == "given" || $0 == "givenname" }
        let last = words.firstIndex { $0 == "last" || $0 == "lastname" || $0 == "surname" || $0 == "family" || $0 == "familyname" }
        if let first, let last { return last < first ? .excluded : .item(.fullName) }
        if contains("firstname") || contains("givenname") || has("fname") || joined == "first" || (has("first") && has("name")) {
            return .item(.firstName)
        }
        if contains("lastname") || contains("surname") || contains("familyname") || has("lname") || joined == "last"
            || (has("last") && has("name")) {
            return .item(.lastName)
        }
        let notAPersonName = ["school", "college", "university", "course", "class", "file", "user", "program",
                              "business", "organization", "org", "event", "project", "product", "middle", "nick",
                              "bank", "account", "institution", "agency", "store", "vendor", "brand"]
        if has("name") || contains("fullname") || contains("yourname") || contains("printname") {
            if notAPersonName.contains(where: { joined.contains($0) }) { return .excluded }
            return .item(.fullName)
        }
        return .noMatch
    }

    /// The email whose label the field names ("School Email" → your email labelled School), else nil for
    /// the default. An index into `profile.filledEmails`.
    static func emailIndex(for field: Field, in profile: Profile) -> Int? {
        let words = Set(tokens(field.name) + tokens(field.toolTip ?? ""))
        let generic: Set<String> = ["email", "mail", "e", "address", "my", "main", "primary"]
        return profile.filledEmails.indices.dropFirst().first { i in
            tokens(profile.filledEmails[i].label).contains { $0.count >= 2 && !generic.contains($0) && words.contains($0) }
        }
    }

    /// "Applicant_Email[0]" → ["applicant", "email"]; "fName" → ["f", "name"]… camel case is split too,
    /// but common short forms ("fname", "dob") stay whole.
    static func tokens(_ s: String) -> [String] {
        var spaced = ""
        var prev: Character?
        for ch in s {
            if let p = prev, p.isLowercase, ch.isUppercase { spaced.append(" ") }
            spaced.append(ch)
            prev = ch
        }
        let parts = spaced.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        // Drop array indices and form-generator noise ("topmostSubform", "[0]", "txt").
        let noise: Set<String> = ["0", "1", "txt", "text", "field", "fld", "tf", "topmostsubform", "page1", "form1", "subform"]
        var cleaned = parts.filter { !noise.contains($0) }
        // Rejoin "f name" / "l name" that camel-case splitting broke apart, after a prefix too ("Applicant_fName").
        var i = 0
        while i + 1 < cleaned.count {
            if ["f", "l", "m"].contains(cleaned[i]), cleaned[i + 1] == "name" {
                cleaned.replaceSubrange(i...i + 1, with: [cleaned[i] + "name"])
            }
            i += 1
        }
        return cleaned
    }
}

extension AutoFill {
    /// A text form field, as the My Info panel and Fill My Info see it.
    struct Field: Equatable, Sendable {
        var name: String
        var toolTip: String?
        var value: String
        var page: Int
        /// PDF user space of the page.
        var rect: CGRect
    }

    /// A field that one of your details fits.
    struct FieldMatch: Equatable, Sendable, Identifiable {
        var field: Field
        var item: ProfileItem
        var value: String
        var alreadyFilled: Bool
        var id: String { "\(field.page)-\(field.name)-\(positionKey(field.rect.minX.rounded(.towardZero)))-\(positionKey(field.rect.minY.rounded(.towardZero)))" }
    }

    /// What Fill My Info will do: each field one of your details matches (and that detail isn't empty),
    /// and whether the field already has something in it (those are left alone).
    static func plan(fields: [Field], profile: Profile, address: Profile.Address?) -> [FieldMatch] {
        let items = fields.map { field -> ProfileItem? in
            // The tooltip only speaks when the name says nothing either way: a field named as someone
            // else's ("Guardian_Phone") stays empty even with a generic tooltip ("Phone number").
            let byName = verdict(field.name)
            let chosen = byName == .noMatch ? field.toolTip.map(verdict) ?? .noMatch : byName
            return chosen.item
        }
        // A form with an address box but no boxes for the rest of it wants the whole address there.
        let restOfAddress: Set<ProfileItem> = [.street2, .city, .state, .zip]
        let oneBox = !items.contains { $0.map(restOfAddress.contains) == true }
        return zip(fields, items).compactMap { field, found in
            guard var item = found else { return nil }
            if item == .street, oneBox { item = .fullAddress }
            let value = item == .email ? profile.value(.email, email: emailIndex(for: field, in: profile))
                                       : profile.value(item, address: address)
            guard !value.isEmpty else { return nil }
            let filled = !field.value.trimmingCharacters(in: .whitespaces).isEmpty
            return FieldMatch(field: field, item: item, value: value, alreadyFilled: filled)
        }
    }
}
