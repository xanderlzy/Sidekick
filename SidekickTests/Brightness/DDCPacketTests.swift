import Testing
@testable import Sidekick

struct DDCPacketTests {
    @Test func theBrightnessReadRequestIsChecksummedForTheMonitorsAddress() {
        // 0x6E ^ 0x51 ^ 0x82 ^ 0x01 ^ 0x10 = 0xAC
        #expect(DDCPacket.readBrightness == [0x82, 0x01, 0x10, 0xAC])
    }

    @Test func aBrightnessWriteCarriesTheValueBigEndian() {
        // 0x6E ^ 0x51 ^ 0x84 ^ 0x03 ^ 0x10 ^ 0x00 ^ 0x32 = 0x9A
        #expect(DDCPacket.writeBrightness(50) == [0x84, 0x03, 0x10, 0x00, 0x32, 0x9A])
    }

    /// A well-formed VCP reply for brightness 40 of 100, checksummed from the host's address (0x50).
    private let valid: [UInt8] = {
        var bytes: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x28]
        bytes.append(bytes.reduce(0x50, ^))
        return bytes + [0x00]
    }()

    @Test func aValidReplyGivesTheCurrentAndMaximum() {
        let reply = DDCPacket.parseBrightnessReply(valid)
        #expect(reply?.current == 40)
        #expect(reply?.maximum == 100)
    }

    @Test func aReplyThatIsntAWellFormedBrightnessAnswerIsRejected() {
        var random = valid; random[2] = 0x5D // the HDMI port's noise: no 0x02 opcode
        var failed = valid; failed[3] = 0x01 // "unsupported VCP code"
        var otherCode = valid; otherCode[4] = 0x12
        var badChecksum = valid; badChecksum[10] ^= 0xFF
        var noMaximum = valid; noMaximum[6] = 0; noMaximum[7] = 0
        noMaximum[10] = noMaximum[0..<10].reduce(0x50, ^)
        for reply in [random, failed, otherCode, badChecksum, noMaximum, Array(valid.prefix(8)), [UInt8](repeating: 0, count: 12)] {
            #expect(DDCPacket.parseBrightnessReply(reply) == nil)
        }
    }
}
