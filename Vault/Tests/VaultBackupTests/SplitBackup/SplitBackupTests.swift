import CryptoKit
import Foundation
import Testing
import VaultCore
@testable import VaultBackup

struct SplitBackupTests {
    private let contents = SplitBackupContents(
        password: "correct horse battery staple",
        note: "Café: the phrase's password is in the safe.",
    )

    /// These were made by an implementation in Python that shares no code with Vault, from `docs/split-backup.md`,
    /// where
    /// they're published. Sheets are on paper, so neither the format nor these may ever change.
    private static let publishedSheets = [
        // swiftlint:disable line_length
        "VAULT-SPLIT-BACKUP:AEAACAQDAQCQMBYIBEFAWDANBYHQCMBRGIZTINJWG44DSOR3HQ6T4P2AIFBEGRCFIZDUQSKKJNGE2TSPKBIVEU2UKVLFOWCZLJNVYXK6L5QGCYTDMRSWMZ3INFVGW3DNNZXZBEMSSOKJLFUXTCMZVGYM7K5SVHVVHLPGZOUENK43UYEBQWQU3VS7VJ4JOEUEQBLIV7DPPKGARXSLCL6K2KCURM2OB5Y6CVEBGCNJOXWGCUNBDIAWKLIFLPXIWP3YVFQU3D5CDETFLWKKRJCBRM75TUAHY6XLWMCFONQ3XCL5P7U2FE2S3465FDZWBZT4XXSKSQVEDZECXMYUINZ7RZYXPF7CQ7QETL45YEF3ZQMUYPH7HE7TCMMFW5U2S2SMAUCTDJTD6EYNMQBQJM4NMRKEXRTEODCMAIEHA2DZBFKO4FALBHUON5BU5FRLO4XRYECD5E5FFSX4RLBZWBC3YPSQQZYV5GWERLN3VUFYS7L227ANIMQQW76VLQKKDRRJF2KZW6FU4WZGODRSRMLHMV3SR7L4JIJXWWRQJRVIGWZ2RPERBLQYNZ5WHIRMYF4IPVONLVOHZ3IJLWZQGKX6GNYMWQOV7G2INPR6BPVUNVRUYS7PHBBMQFI7WFQRJCNVAXXLVEMTSUYEUDWFRM2Q7PRJ6CDMCVN6ZFRUJ7MYKVQGQ4HZGWXYQIK6ABV4NGSJJPTRC5B2A64OQTBKUHUGSUEVGOIEZR66HLK2KDUWOLV64HHZIVQENIZWRC7KUJPEC5XEWHCTNX7WKIYDCTT54XKUHIZFY72MSB7O4AHA3QANN3VRQJQCVKLA2M5QZEKB2LL3BGEZXPIM63TAYZJDVASVGEVSL2LKXCXQNKHRNSCYKPKNDVJLMHUCQU7FHKKGC5ZGT3KGTQ5PSQVCYYXQO5FZRHLWTZGT66CSPKFMDB42UPNNQ6RWE6RZFRT7LBJEY4D5K2RITMYCGEHLIJ2RYP5UF5KHUP672LXCLEBOMU",
        "VAULT-SPLIT-BACKUP:AEAACAQDAQCQMBYIBEFAWDANBYHQEIBAEAQCAIBAEAQCAIBAEAQCAIDAMBQGAYDAMBQGAYDAMBQGAYDAOBYXE43UOV3HO6DZPJ5XY7L6P6AIDAUDQSCYNB4IRGFIXDENR2HZBEMSSOKJLFUXTCMZVGYM7K5SVHVVHLPGZOUENK43UYEBQWQU3VS7VJ4JOEUEQBLIV7DPPKGARXSLCL6K2KCURM2OB5Y6CVEBGCNJOXWGCUNBDIAWKLIFLPXIWP3YVFQU3D5CDETFLWKKRJCBRM75TUAHY6XLWMCFONQ3XCL5P7U2FE2S3465FDZWBZT4XXSKSQVEDZECXMYUINZ7RZYXPF7CQ7QETL45YEF3ZQMUYPH7HE7TCMMFW5U2S2SMAUCTDJTD6EYNMQBQJM4NMRKEXRTEODCMAIEHA2DZBFKO4FALBHUON5BU5FRLO4XRYECD5E5FFSX4RLBZWBC3YPSQQZYV5GWERLN3VUFYS7L227ANIMQQW76VLQKKDRRJF2KZW6FU4WZGODRSRMLHMV3SR7L4JIJXWWRQJRVIGWZ2RPERBLQYNZ5WHIRMYF4IPVONLVOHZ3IJLWZQGKX6GNYMWQOV7G2INPR6BPVUNVRUYS7PHBBMQFI7WFQRJCNVAXXLVEMTSUYEUDWFRM2Q7PRJ6CDMCVN6ZFRUJ7MYKVQGQ4HZGWXYQIK6ABV4NGSJJPTRC5B2A64OQTBKUHUGSUEVGOIEZR66HLK2KDUWOLV64HHZIVQENIZWRC7KUJPEC5XEWHCTNX7WKIYDCTT54XKUHIZFY72MSB7O4AHA3QANN3VRQJQCVKLA2M5QZEKB2LL3BGEZXPIM63TAYZJDVASVGEVSL2LKXCXQNKHRNSCYKPKNDVJLMHUCQU7FHKKGC5ZGT3KGTQ5PSQVCYYXQO5FZRHLWTZGT66CSPKFMDB42UPNNQ6RWE6RZFRT7LBJEY4D5K2RITMYCGEHLIJ2RYP5UF5KHUP672LXBGHBYZA",
        "VAULT-SPLIT-BACKUP:AEAACAQDAQCQMBYIBEFAWDANBYHQGQCAIBAEAQCAIBAEAQCAIBAEAQCAIBAEAQCAIBAEAQCAIBAEAQCAMBQGAYDAMBQGAYDAMBQGAYDAMCQKBIFAUCQKBIFAUCQKBIFAUCQJBEMSSOKJLFUXTCMZVGYM7K5SVHVVHLPGZOUENK43UYEBQWQU3VS7VJ4JOEUEQBLIV7DPPKGARXSLCL6K2KCURM2OB5Y6CVEBGCNJOXWGCUNBDIAWKLIFLPXIWP3YVFQU3D5CDETFLWKKRJCBRM75TUAHY6XLWMCFONQ3XCL5P7U2FE2S3465FDZWBZT4XXSKSQVEDZECXMYUINZ7RZYXPF7CQ7QETL45YEF3ZQMUYPH7HE7TCMMFW5U2S2SMAUCTDJTD6EYNMQBQJM4NMRKEXRTEODCMAIEHA2DZBFKO4FALBHUON5BU5FRLO4XRYECD5E5FFSX4RLBZWBC3YPSQQZYV5GWERLN3VUFYS7L227ANIMQQW76VLQKKDRRJF2KZW6FU4WZGODRSRMLHMV3SR7L4JIJXWWRQJRVIGWZ2RPERBLQYNZ5WHIRMYF4IPVONLVOHZ3IJLWZQGKX6GNYMWQOV7G2INPR6BPVUNVRUYS7PHBBMQFI7WFQRJCNVAXXLVEMTSUYEUDWFRM2Q7PRJ6CDMCVN6ZFRUJ7MYKVQGQ4HZGWXYQIK6ABV4NGSJJPTRC5B2A64OQTBKUHUGSUEVGOIEZR66HLK2KDUWOLV64HHZIVQENIZWRC7KUJPEC5XEWHCTNX7WKIYDCTT54XKUHIZFY72MSB7O4AHA3QANN3VRQJQCVKLA2M5QZEKB2LL3BGEZXPIM63TAYZJDVASVGEVSL2LKXCXQNKHRNSCYKPKNDVJLMHUCQU7FHKKGC5ZGT3KGTQ5PSQVCYYXQO5FZRHLWTZGT66CSPKFMDB42UPNNQ6RWE6RZFRT7LBJEY4D5K2RITMYCGEHLIJ2RYP5UF5KHUP672LXN22FUL4",
        // swiftlint:enable line_length
    ]

    private static let pairs = [(0, 1), (0, 2), (1, 0), (1, 2), (2, 0), (2, 1)]

    // MARK: - The format

    @Test
    func split_matchesThePublishedVectors() throws {
        let sheets = try SplitBackup.split(contents, randomness: .published)

        #expect(sheets.map(\.code) == Self.publishedSheets)
    }

    @Test(arguments: pairs)
    func contents_ofThePublishedVectors(pair: (Int, Int)) throws {
        let first = try SplitBackupSheet(code: Self.publishedSheets[pair.0])
        let second = try SplitBackupSheet(code: Self.publishedSheets[pair.1])

        #expect(try SplitBackup.contents(of: first, second) == contents)
    }

    // MARK: - Splitting

    @Test(arguments: pairs)
    func contents_anyTwoSheetsGiveThePasswordAndNote(pair: (Int, Int)) throws {
        let sheets = try SplitBackup.split(contents)

        #expect(sheets.map(\.number) == [.one, .two, .three])
        #expect(try SplitBackup.contents(of: sheets[pair.0], sheets[pair.1]) == contents)
    }

    @Test(arguments: SplitBackupSheet.Number.allCases)
    func contents_oneSheetTwice_isRefused(number: SplitBackupSheet.Number) throws {
        let sheet = try #require(SplitBackup.split(contents).first { $0.number == number })

        #expect(throws: SplitBackup.OpenError.sameSheet) {
            try SplitBackup.contents(of: sheet, sheet)
        }
    }

    /// Even for the same password.
    @Test
    func contents_sheetsOfTwoSets_areRefused() throws {
        let first = try SplitBackup.split(contents)
        let second = try SplitBackup.split(contents)

        #expect(first[0].isFromTheSameSet(as: second[1]) == false)
        #expect(throws: SplitBackup.OpenError.differentSets) {
            try SplitBackup.contents(of: first[0], second[1])
        }
    }

    @Test
    func split_isNewEachTime() throws {
        let first = try SplitBackup.split(contents)
        let second = try SplitBackup.split(contents)

        for (one, other) in zip(first, second) {
            #expect(one.setID != other.setID)
            #expect(one.firstHalf != other.firstHalf)
            #expect(one.secondHalf != other.secondHalf)
            #expect(one.box != other.box)
        }
    }

    /// Exactly the bytes that were typed, as any change to them gives a different key. A `String` with an accent equals
    /// one
    /// that spells it another way, so this compares their UTF-8. The byte order mark can't be seen, but can be pasted.
    @Test(arguments: ["\u{FEFF}password", "cafe\u{301}", "caf\u{E9}", " spaces ", "\u{0}null", "👩‍👩‍👧‍👦", ""])
    func contents_areByteForByteWhatWasTyped(text: String) throws {
        let sheets = try SplitBackup.split(SplitBackupContents(password: text, note: text))

        let opened = try SplitBackup.contents(of: sheets[0], sheets[2])

        #expect(Array(opened.password.utf8) == Array(text.utf8))
        #expect(Array(opened.note.utf8) == Array(text.utf8))
    }

    /// Whatever the secret is, there are halves for the other sheets that make one sheet's halves exactly what they
    /// are.
    /// So one sheet rules no secret out, and says nothing about which it is.
    @Test(arguments: SplitBackupSheet.Number.allCases)
    func split_oneSheetsHalvesFitAnySecret(number: SplitBackupSheet.Number) throws {
        let index = Int(number.rawValue) - 1
        let sheet = try SplitBackup.split(contents, randomness: .published)[index]

        for _ in 0 ..< 20 {
            var other = SplitBackup.Randomness.published
            other.secret = .random(count: 32)
            switch number {
            case .one:
                break
            case .two:
                other.a12 = xor(other.secret, sheet.firstHalf)
            case .three:
                other.a13 = xor(other.secret, sheet.firstHalf)
                other.a23 = xor(other.secret, sheet.secondHalf)
            }
            let made = try SplitBackup.split(contents, randomness: other)[index]
            #expect(made.firstHalf == sheet.firstHalf)
            #expect(made.secondHalf == sheet.secondHalf)
        }
    }

    /// So the size of a sheet's code says nothing about the password, or whether there's a note.
    @Test
    func split_everySheetIsTheSameSize() throws {
        let lengths = try [
            SplitBackupContents(password: ""),
            SplitBackupContents(password: "a", note: "b"),
            SplitBackupContents(password: String(repeating: "p", count: 200), note: String(repeating: "n", count: 308)),
        ].flatMap { try SplitBackup.split($0).map(\.code.count) }

        #expect(Set(lengths) == [1021])
    }

    @Test
    func split_longestPasswordAndNote_open() throws {
        let longest = SplitBackupContents(
            password: String(repeating: "é", count: 104),
            note: String(repeating: "n", count: 300),
        )
        let sheets = try SplitBackup.split(longest)

        #expect(try SplitBackup.contents(of: sheets[1], sheets[2]) == longest)
    }

    @Test(arguments: [(509, 0), (0, 509), (209, 300), (70000, 0)])
    func split_passwordAndNoteTooLong_throws(password: Int, note: Int) {
        #expect(throws: SplitBackup.SplitError.contentsTooLong) {
            try SplitBackup.split(SplitBackupContents(
                password: String(repeating: "p", count: password),
                note: String(repeating: "n", count: note),
            ))
        }
    }

    // MARK: - Changed sheets

    /// Changed after it was scanned, or made to look like a sheet: the box says so.
    @Test
    func contents_changedHalfOrBox_isDamaged() throws {
        let sheets = try SplitBackup.split(contents)
        let one = sheets[0]
        var half = one.firstHalf
        half[0] ^= 1
        var box = one.box
        box[100] ^= 1

        let changedHalf = sheet(one, firstHalf: half)
        let changedBoxes = [sheet(one, box: box), sheet(sheets[1], box: box)]

        #expect(throws: SplitBackup.OpenError.damaged) { try SplitBackup.contents(of: changedHalf, sheets[1]) }
        #expect(throws: SplitBackup.OpenError.damaged) { try SplitBackup.contents(of: changedBoxes[0], sheets[1]) }
        #expect(throws: SplitBackup.OpenError.damaged) {
            try SplitBackup.contents(of: changedBoxes[0], changedBoxes[1])
        }
    }

    // MARK: - Codes

    @Test
    func code_readsBackTheSameSheet() throws {
        for sheet in try SplitBackup.split(contents) {
            #expect(try SplitBackupSheet(code: sheet.code) == sheet)
        }
    }

    /// So a QR code holds it in the least room.
    @Test
    func code_isAllCapitalsAndDigits() throws {
        let allowed = CharacterSet(charactersIn: "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:")
        for sheet in try SplitBackup.split(contents) {
            #expect(sheet.code.unicodeScalars.allSatisfy { allowed.contains($0) })
        }
    }

    @Test(arguments: ["", "https://example.com", "vault-split-backup:AEAA", "VAULT-SPLIT-BACKUP"])
    func init_notASheet(text: String) {
        #expect(SplitBackupSheet.isSheet(text) == false)
        #expect(throws: SplitBackupSheet.CodeError.notASheet) { try SplitBackupSheet(code: text) }
    }

    @Test
    func init_damagedCode_isRefused() throws {
        let code = try #require(Self.publishedSheets.first)
        var misread = Array(code)
        misread[500] = misread[500] == "A" ? "B" : "A"
        let damaged = [
            "VAULT-SPLIT-BACKUP:",
            "VAULT-SPLIT-BACKUP:****",
            "VAULT-SPLIT-BACKUP:AEAA",
            String(misread),
            String(code.dropLast(8)),
            code + "AAAAAAAA",
            code.lowercased().replacingOccurrences(of: "vault-split-backup:", with: "VAULT-SPLIT-BACKUP:é"),
            "VAULT-SPLIT-BACKUP:" + String(repeating: "A", count: 5000),
        ]

        for text in damaged {
            #expect(throws: SplitBackupSheet.CodeError.damaged) { try SplitBackupSheet(code: text) }
        }
    }

    /// With a checksum that's right, so it's the field itself that's refused.
    @Test(arguments: [(0, 0), (17, 0), (17, 4)] as [(Int, UInt8)])
    func init_fieldThatCantBe_isRefused(offset: Int, value: UInt8) throws {
        let code = try changingPublishedSheet { $0[offset] = value }

        #expect(throws: SplitBackupSheet.CodeError.damaged) { try SplitBackupSheet(code: code) }
    }

    @Test
    func init_newerVersion_saysSo() throws {
        let code = try changingPublishedSheet { $0[0] = 2 }

        #expect(throws: SplitBackupSheet.CodeError.newerVersion) { try SplitBackupSheet(code: code) }
    }

    @Test
    func init_fuzzed_neverCrashes() throws {
        let code = Array(Self.publishedSheets[0].utf8)
        for _ in 0 ..< 2000 {
            var bytes = code
            for _ in 0 ..< Int.random(in: 1 ... 4) {
                bytes[Int.random(in: bytes.indices)] = .random(in: .min ... .max)
            }
            _ = try? SplitBackupSheet(code: String(
                decoding: bytes.prefix(.random(in: 0 ... bytes.count)),
                as: UTF8.self,
            ))
        }
    }

    // MARK: - What's shown

    @Test
    func setCode_isTheSameOnEverySheetOfASet() throws {
        let sheets = try SplitBackup.split(contents, randomness: .published)

        #expect(sheets.map(\.setCode) == ["000-G40", "000-G40", "000-G40"])
    }

    /// So neither the password nor a half can end up in a log or a crash report.
    @Test
    func descriptions_areRedacted() throws {
        let sheet = try #require(SplitBackup.split(contents).first)
        var dumped = ""
        dump(contents, to: &dumped)
        dump(sheet, to: &dumped)

        for text in ["\(contents)", "\(sheet)", String(reflecting: contents), String(reflecting: sheet), dumped] {
            #expect(!text.contains("correct"))
            #expect(!text.contains("safe"))
            #expect(!text.contains("bytes"))
        }
    }

    // MARK: - Helpers

    private func sheet(_ sheet: SplitBackupSheet, firstHalf: Data? = nil, box: Data? = nil) -> SplitBackupSheet {
        SplitBackupSheet(
            setID: sheet.setID,
            number: sheet.number,
            firstHalf: firstHalf ?? sheet.firstHalf,
            secondHalf: sheet.secondHalf,
            box: box ?? sheet.box,
        )
    }

    private func changingPublishedSheet(_ change: (inout Data) -> Void) throws -> String {
        let encoded = String(Self.publishedSheets[0].dropFirst("VAULT-SPLIT-BACKUP:".count))
        var bytes = try Data(encoded.base32DecodedData.dropLast(4))
        change(&bytes)
        bytes += Data(SHA256.hash(data: bytes).prefix(4))
        return "VAULT-SPLIT-BACKUP:" + bytes.base32EncodedString.trimmingCharacters(in: ["="])
    }

    private func xor(_ lhs: Data, _ rhs: Data) -> Data {
        Data(zip(lhs, rhs).map { $0 ^ $1 })
    }
}

extension SplitBackup.Randomness {
    /// What the published sheets were made with, in place of random bytes.
    static let published = SplitBackup.Randomness(
        setID: Data(0 ..< 16),
        secret: Data(16 ..< 48),
        a12: Data(48 ..< 80),
        a13: Data(80 ..< 112),
        a23: Data(112 ..< 144),
        nonce: Data(144 ..< 156),
    )
}
