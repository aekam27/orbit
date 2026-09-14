import Foundation

@main struct ParallelYouTests {
    static func main() throws {
        var cases = 0
        func check(_ condition: Bool, _ name: String) {
            precondition(condition, name)
            cases += 1
        }
        func expectFailure(_ name: String, contains: String? = nil, _ work: () throws -> Void) {
            do {
                try work()
                preconditionFailure(name)
            } catch {
                if let contains {
                    precondition(error.localizedDescription.contains(contains), name)
                }
                cases += 1
            }
        }
        func data(_ object: [String: Any]) throws -> Data {
            try JSONSerialization.data(withJSONObject: object)
        }
        func envelope(_ text: String, status: String = "completed") throws -> Data {
            try data(["status": status, "output": [
                ["type": "reasoning", "summary": []],
                ["type": "message", "content": [["type": "output_text", "text": text]]]
            ]])
        }

        let goodText = #"{"spark":" Try a tiny public prototype. ","step":"Sketch its first screen in ten minutes.","check":"Ask one intended user whether it solves their problem."}"#
        let parsed = try ParallelAPI.parse(envelope(goodText), statusCode: 200)
        check(parsed.spark == "Try a tiny public prototype.", "valid response parsed and trimmed")
        check(parsed.step.contains("ten minutes"), "step is independently decoded")
        check(parsed.check.hasPrefix("Ask"), "check is independently decoded")
        let split = goodText.index(goodText.startIndex, offsetBy: 45)
        let fragmented = try data(["status": "completed", "output": [["type": "message", "content": [
            ["type": "output_text", "text": String(goodText[..<split])],
            ["type": "output_text", "text": String(goodText[split...])]
        ]]]])
        check(try ParallelAPI.parse(fragmented, statusCode: 200) == parsed, "multiple text fragments are combined")
        expectFailure("truncated response is rejected", contains: "stopped") {
            _ = try ParallelAPI.parse(envelope(goodText, status: "incomplete"), statusCode: 200)
        }
        let refusal = try data(["status": "completed", "output": [["type": "message", "content": [["type": "refusal", "refusal": "Declined"]]]]])
        expectFailure("refusal is explicit", contains: "different angle") { _ = try ParallelAPI.parse(refusal, statusCode: 200) }
        expectFailure("missing output rejected") { _ = try ParallelAPI.parse(data(["status": "completed"]), statusCode: 200) }
        expectFailure("empty output rejected") { _ = try ParallelAPI.parse(data(["status": "completed", "output": []]), statusCode: 200) }
        expectFailure("invalid JSON rejected") { _ = try ParallelAPI.parse(envelope("invalid"), statusCode: 200) }
        expectFailure("blank field rejected") {
            _ = try ParallelAPI.parse(envelope(#"{"spark":"  ","step":"Do it.","check":"Test it."}"#), statusCode: 200)
        }
        expectFailure("missing field rejected") {
            _ = try ParallelAPI.parse(envelope(#"{"spark":"An idea.","step":"Do it."}"#), statusCode: 200)
        }
        expectFailure("unknown field rejected") {
            _ = try ParallelAPI.parse(envelope(#"{"spark":"An idea.","step":"Do it.","check":"Test it.","extra":"No"}"#), statusCode: 200)
        }
        let overlong = String(repeating: "word ", count: 61)
        let longJSON = String(data: try data(["spark": overlong, "step": "Do it.", "check": "Test it."]), encoding: .utf8)!
        expectFailure("overlong perspective rejected") { _ = try ParallelAPI.parse(envelope(longJSON), statusCode: 200) }
        expectFailure("unauthorized maps to rejected key", contains: "rejected") { _ = try ParallelAPI.parse(Data(), statusCode: 401) }
        expectFailure("forbidden maps to project access", contains: "permission") { _ = try ParallelAPI.parse(Data(), statusCode: 403) }
        expectFailure("missing model is explicit", contains: "model") { _ = try ParallelAPI.parse(Data(), statusCode: 404) }
        expectFailure("rate limit is explicit", contains: "rate limit") { _ = try ParallelAPI.parse(Data(), statusCode: 429) }
        let quota = try data(["error": ["code": "insufficient_quota", "message": "Never surface server-provided text."]])
        expectFailure("quota differs from rate limit", contains: "credits") { _ = try ParallelAPI.parse(quota, statusCode: 429) }
        expectFailure("server outage is explicit", contains: "temporarily") { _ = try ParallelAPI.parse(Data(), statusCode: 503) }
        expectFailure("redirect is rejected", contains: "HTTP 307") { _ = try ParallelAPI.parse(Data(), statusCode: 307) }

        check(try ParallelAPI.validatedInput("  hello\n") == "hello", "input trimmed")
        expectFailure("blank input rejected") { _ = try ParallelAPI.validatedInput(" \n ") }
        check(try ParallelAPI.validatedInput(String(repeating: "é", count: 6_000)).count == 6_000, "limit counts characters")
        expectFailure("long input rejected without truncation") { _ = try ParallelAPI.validatedInput(String(repeating: "a", count: 6_001)) }

        let fixtureCredential = "fixture-credential-do-not-send"
        let request = try ParallelAPI.request(thought: "A new way to save ideas.", key: fixtureCredential)
        let bodyData = request.httpBody!
        let body = try JSONSerialization.jsonObject(with: bodyData) as! [String: Any]
        check(request.url?.absoluteString == "https://api.openai.com/v1/responses" && request.httpMethod == "POST", "fixed HTTPS endpoint")
        check(request.value(forHTTPHeaderField: "Authorization") == "Bearer " + fixtureCredential, "credential is only in auth header")
        check(!String(data: bodyData, encoding: .utf8)!.contains(fixtureCredential), "credential never in request text")
        check(body["store"] as? Bool == false && body["max_output_tokens"] as? Int == 900, "storage and output limits explicit")
        check(body["model"] as? String == "gpt-4.1-mini", "documented model selected")
        let text = body["text"] as! [String: Any]
        let format = text["format"] as! [String: Any]
        let schema = format["schema"] as! [String: Any]
        check(format["type"] as? String == "json_schema" && format["strict"] as? Bool == true, "strict structured response requested")
        check(schema["additionalProperties"] as? Bool == false && (schema["required"] as? [String])?.count == 3, "only three required perspectives")
        check(body["tools"] == nil && body["previous_response_id"] == nil, "no tools or previous conversations sent")
        print("PASS: \(cases) Parallel You contract and error checks; no network or Keychain access")
    }
}
