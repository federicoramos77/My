import PersonalFirebase

struct CancelPersonaCreationContext: RequestContext {
    let requestID: String
    var dictionary: [String: any Sendable] { ["requestID": requestID] }
}
