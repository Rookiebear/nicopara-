import Foundation
import Testing
@testable import NicoKit

@Suite struct UploadsTests {
    @Test func parsesStatuses() throws {
        func item(_ id: String, _ extra: String) -> String {
            #"{\#(extra)"essential":{"type":"essential","id":"\#(id)","title":"動画","registeredAt":"2020-01-01T00:00:00+09:00","duration":60}}"#
        }
        let items = [
            item("sm1", #""isHidden":false,"isDeleted":false,"#),
            item("sm2", #""isHidden":true,"isDeleted":false,"#),
            item("sm3", #""isHidden":true,"publishTimerDetail":{"status":"reserved","publishedAt":"2020-02-01T00:00:00+09:00"},"#),
            item("sm4", #""isHidden":false,"isDeleted":true,"publishTimerDetail":null,"#),
            #"{"isHidden":false}"#,
        ].joined(separator: ",")
        let body = Data(#"{"meta":{"status":200},"data":{"totalCount":9,"totalItemCount":9,"items":[\#(items)]}}"#.utf8)
        let page = try UploadedVideosPage.parse(body)
        #expect(page.videos.map(\.id.rawValue) == ["sm1", "sm2", "sm3", "sm4"])
        #expect(page.videos.map(\.status) == [
            .published, .hidden, .reserved(Date(timeIntervalSince1970: 1_580_482_800)), .deleted,
        ])
        #expect(page.totalCount == 9)
        #expect(page.receivedCount == 5)
    }
}
