import Testing

@testable import SitrCore

@Suite struct DomainInputTests {
    @Test func aLongInvalidNameIsEchoedShortened() {
        let long = String(repeating: "a", count: 64) + ".com"
        #expect(
            DomainInput.normalize(long)
                == .failure(SitrError("\"\(String(repeating: "a", count: 40))…\" is not a valid domain")))
        #expect(DomainInput.normalize("bad name") == .failure(SitrError("\"bad name\" is not a valid domain")))
    }
}
