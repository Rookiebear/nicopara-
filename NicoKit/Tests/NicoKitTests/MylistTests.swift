import Foundation
import Testing
@testable import NicoKit

@Suite struct MylistTests {
    private func fixture(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    @Test func parsesItemsAndSkipsDeleted() throws {
        let page = try MylistPage.parse(fixture("mylist"), page: 1)
        #expect(page.mylist.id == "123")
        #expect(page.mylist.itemsCount == 3)
        #expect(page.mylist.defaultSort == MylistSort(key: .addedAt, order: .asc))
        #expect(page.mylist.ownerName == "作成者")
        #expect(page.items.map(\.id) == ["1000000001", "1000000003"])
        #expect(page.items.map(\.memo) == [nil, "メモ"])
        #expect(page.hasNext)
    }

    @Test func parsesList() throws {
        let body = Data(#"""
        {"meta":{"status":200},"data":{"totalCount":1,"hasNext":false,"mylists":[
          {"id":5,"isPublic":false,"name":"あとで","description":"","defaultSortKey":"title","defaultSortOrder":"asc",
           "itemsCount":12,"sampleItems":[],"followerCount":0,"createdAt":"2020-01-01T00:00:00+09:00","isFollowing":false}]}}
        """#.utf8)
        let page = try MylistsPage.parse(body)
        #expect(page.mylists.first == Mylist(id: "5", name: "あとで", itemsCount: 12, defaultSort: .init(key: .title, order: .asc)))
        #expect(!page.hasNext)
    }

    // 件数を付けると、サーバーが500を返すことがある。
    @Test func listURLHasNoPageSize() {
        #expect(NicoClient.mylistListURL(of: "me").absoluteString
                == "https://nvapi.nicovideo.jp/v1/users/me/mylists?sampleItemCount=1")
    }

    @Test func readsLinks() {
        #expect(Mylist.id(inLink: "https://www.nicovideo.jp/user/4/mylist/123?ref=x") == "123")
        #expect(Mylist.id(inLink: "https://www.nicovideo.jp/mylist/456") == "456")
        #expect(Mylist.id(inLink: "https://sp.nicovideo.jp/my/mylist/#/789") == "789")
        #expect(Mylist.id(inLink: "https://www.nicovideo.jp/watch/sm9") == nil)
        #expect(Mylist.id(inLink: "mylist/123") == nil)
    }

    @Test func itemIDComesFromTheThread() throws {
        #expect(try VideoInfo.parse(watchResponse: fixture("watch-sm9")).threadID == "1173108780")
    }

    // 組み立てるだけで、送らない。
    @Test func buildsWriteRequests() {
        let client = NicoClient()
        let add = client.addToMylistRequest("5", itemID: "1173108780")
        #expect(add.httpMethod == "POST")
        #expect(add.url?.absoluteString == "https://nvapi.nicovideo.jp/v1/users/me/mylists/5/items?itemId=1173108780")
        #expect(add.value(forHTTPHeaderField: "X-Request-With") != nil)

        let create = client.saveMylistRequest(Mylist(id: "", name: "A+B & C"))
        #expect(create.httpMethod == "POST")
        #expect(create.httpBody.map { String(decoding: $0, as: UTF8.self) }
                == "name=A%2BB%20%26%20C&description=&isPublic=false&defaultSortKey=addedAt&defaultSortOrder=desc")
        #expect(client.saveMylistRequest(Mylist(id: "5", name: "x")).httpMethod == "PUT")
    }
}
