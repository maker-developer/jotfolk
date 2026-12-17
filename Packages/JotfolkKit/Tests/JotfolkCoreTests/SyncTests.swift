import Foundation
import Testing
@testable import JotfolkCore

@Suite("Sync records and requests")
struct SyncTests {
    private let config = CloudConfig.jotfolk
    private let id = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000101")!

    @Test func readsPostgresTimestamps() throws {
        let base = Date(timeIntervalSince1970: 1_797_242_400) // 2026-12-14T10:00:00Z
        #expect(SyncDates.date("2026-12-14T10:00:00+00:00") == base)
        #expect(SyncDates.date("2026-12-14T10:00:00Z") == base)
        #expect(SyncDates.date("2026-12-14 10:00:00+00") == base)
        let micro = try #require(SyncDates.date("2026-12-14T10:00:00.123456+00:00"))
        #expect(abs(micro.timeIntervalSince(base) - 0.123456) < 0.000_01)
        #expect(SyncDates.date("2026-12-14T12:00:00+02:00") == base)
        #expect(SyncDates.date("not a date") == nil)
    }

    @Test func writesTimestampsTheServerReadsBack() throws {
        let date = Date(timeIntervalSince1970: 1_797_242_400.25)
        let text = SyncDates.string(date)
        #expect(text == "2026-12-14T10:00:00.250Z")
        #expect(SyncDates.date(text) == date)
    }

    @Test func pushSendsRecordsAndDevice() throws {
        let record = SyncRecord(kind: .block, id: id, data: ["text": "Hola"], modifiedAt: Date(timeIntervalSince1970: 1_797_242_400))
        let request = SyncAPI.push(config, accessToken: "tok", records: [record, .deletion(.page, id, at: Date(timeIntervalSince1970: 0))], device: "dev-1")
        #expect(request.url?.absoluteString == "https://xpwcibtudsdzpactqxzl.supabase.co/rest/v1/rpc/sync_push_v3")
        #expect(try JSONValue(data: try #require(request.httpBody))["share"] == .null)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
        #expect(request.value(forHTTPHeaderField: "apikey") == config.publishableKey)
        let body = try JSONValue(data: try #require(request.httpBody))
        #expect(body["device"] == "dev-1")
        let sent = try #require(body["records"]?.arrayValue)
        #expect(sent.count == 2)
        #expect(sent[0]["kind"] == "block")
        #expect(sent[0]["id"] == "6a0f0c1e-0000-4000-8000-000000000101")
        #expect(sent[0]["data"]?["text"] == "Hola")
        #expect(sent[0]["deleted"] == false)
        #expect(sent[0]["modified_at"] == "2026-12-14T10:00:00.000Z")
        #expect(sent[1]["deleted"] == true)
    }

    @Test func pullAsksForWhatCameAfter() {
        let request = SyncAPI.pull(config, accessToken: "tok", after: 42, limit: 100)
        #expect(request.url?.absoluteString ==
            "https://xpwcibtudsdzpactqxzl.supabase.co/rest/v1/sync_records?select=kind,id,data,deleted,modified_at,device_id,seq,share_id&seq=gt.42&order=seq.asc&limit=100")
        #expect(request.httpMethod == "GET")
    }

    @Test func readsPulledRowsAndSkipsUnknownKinds() throws {
        let body = """
        [{"kind":"page","id":"6a0f0c1e-0000-4000-8000-000000000101","data":{"title":"Hola"},"deleted":false,
          "modified_at":"2026-12-14T10:00:00+00:00","device_id":"dev-2","seq":7},
         {"kind":"sticker","id":"6a0f0c1e-0000-4000-8000-000000000102","data":{},"deleted":false,
          "modified_at":"2026-12-14T10:00:00+00:00","device_id":"dev-2","seq":9}]
        """
        let records = try SyncAPI.records(fromPull: Data(body.utf8))
        #expect(records.count == 1)
        #expect(records[0].kind == .page)
        #expect(records[0].id == id)
        #expect(records[0].data["title"] == "Hola")
        #expect(records[0].deviceID == "dev-2")
        #expect(records[0].seq == 7)
        // The next pull starts after the skipped row too.
        #expect(SyncAPI.lastSeq(fromPull: Data(body.utf8)) == 9)
    }

    @Test func appliesOthersChangesParentsFirstAndKeepsLocalEdits() {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID()
        let t0 = Date(timeIntervalSince1970: 100)
        let pulled = [
            SyncRecord(kind: .block, id: a, data: ["text": "1"], modifiedAt: t0, deviceID: "other", seq: 1),
            SyncRecord(kind: .page, id: b, modifiedAt: t0, deviceID: "other", seq: 2),
            SyncRecord(kind: .block, id: c, modifiedAt: t0, deviceID: "me", seq: 3),
            SyncRecord(kind: .block, id: d, modifiedAt: t0, deviceID: "other", seq: 4),
            SyncRecord(kind: .block, id: a, data: ["text": "2"], modifiedAt: t0.addingTimeInterval(1), deviceID: "other", seq: 5),
        ]
        let pending: Set = [SyncAPI.key(.block, d)]
        let apply = SyncAPI.toApply(pulled, device: "me", pending: pending)
        #expect(apply.map(\.id) == [b, a])
        #expect(apply[1].data["text"] == "2")
    }

    @Test func readsPushResults() throws {
        let a = "6a0f0c1e-0000-4000-8000-000000000101", b = "6a0f0c1e-0000-4000-8000-000000000102"
        let json = """
        [{"kind":"block","id":"\(a)","status":"stored","seq":12},
         {"kind":"block","id":"\(b)","status":"conflict","seq":"9","data":{"text":"Hi"},"deleted":false,
          "modified_at":"2026-12-14T10:00:00+00:00","device_id":"other"},
         {"kind":"page","id":"\(a)","status":"lost","seq":3}]
        """
        let results = try SyncAPI.pushResults(from: Data(json.utf8))
        #expect(results.map(\.status) == [.stored, .conflict, .lost])
        #expect(results[0].seq == 12)
        #expect(results[1].current?.data["text"] == "Hi")
        #expect(results[1].current?.seq == 9)
        #expect(results[1].current?.deviceID == "other")
    }

    @Test func splitsPushesBySizeAndCount() {
        let small = (0..<5).map { _ in SyncRecord(kind: .block, id: UUID(), modifiedAt: .now) }
        #expect(SyncAPI.batches(small, limit: 2).map(\.count) == [2, 2, 1])
        let big = SyncRecord(kind: .conversation, id: UUID(), data: ["text": .string(String(repeating: "x", count: 2_000))], modifiedAt: .now)
        #expect(SyncAPI.batches([big, big, big], limit: 10, bytes: 3_000).map(\.count) == [1, 1, 1])
        #expect(SyncAPI.batches([]).isEmpty)
    }

    @Test func filesGoToThePersonsFolder() {
        let request = SyncAPI.upload(config, accessToken: "tok", userID: "ABC", hash: "ff00", data: Data([1, 2]))
        #expect(request.url?.path == "/storage/v1/object/user-files/abc/ff00")
        #expect(request.httpMethod == "POST")
        let download = SyncAPI.download(config, accessToken: "tok", userID: "abc", hash: "ff00")
        #expect(download.url?.path == "/storage/v1/object/authenticated/user-files/abc/ff00")
    }

    @Test func aFileThatIsAlreadyThereCountsAsUploaded() {
        #expect(SyncAPI.uploadSucceeded(status: 200, data: Data()))
        #expect(SyncAPI.uploadSucceeded(status: 409, data: Data()))
        #expect(SyncAPI.uploadSucceeded(status: 400, data: Data(#"{"statusCode":"409","error":"Duplicate","message":"The resource already exists"}"#.utf8)))
        #expect(!SyncAPI.uploadSucceeded(status: 400, data: Data(#"{"statusCode":"413","error":"Payload too large"}"#.utf8)))
        #expect(!SyncAPI.uploadSucceeded(status: 403, data: Data()))
    }

    @Test func fieldsRoundTrip() {
        let date = Date(timeIntervalSince1970: 1_234.5)
        #expect(SyncFields.date(SyncFields.date(date)) == date)
        #expect(SyncFields.date(SyncFields.date(nil as Date?)) == nil)
        #expect(SyncFields.uuid(SyncFields.uuid(id)) == id)
        #expect(SyncFields.bytes(SyncFields.bytes(Data([0, 255, 7]))) == Data([0, 255, 7]))
        #expect(SyncFields.int(.number(3)) == 3)
        #expect(SyncFields.bool(.bool(true)) == true)
    }

    @Test func readsFailures() {
        #expect(SyncFailure.from(status: 401, data: Data()) == .unauthorized)
        #expect(SyncFailure.from(status: 400, data: Data(#"{"message":"Send an array of at most 500 records."}"#.utf8))
            == .server(400, "Send an array of at most 500 records."))
    }
}
