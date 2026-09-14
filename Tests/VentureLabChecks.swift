import Foundation

@main struct VentureLabChecks {
    @MainActor static func main() async throws {
        var cases = 0
        func check(_ condition: Bool, _ name: String) {
            precondition(condition, name)
            cases += 1
        }
        func fails(_ name: String, contains: String? = nil, _ work: () throws -> Void) {
            do {
                try work()
                preconditionFailure(name)
            } catch {
                if let contains { precondition(error.localizedDescription.contains(contains), name) }
                cases += 1
            }
        }
        func data(_ object: [String: Any]) throws -> Data {
            try JSONSerialization.data(withJSONObject: object)
        }
        func envelope(_ payload: Data, status: String = "completed") throws -> Data {
            try data(["status": status, "output": [
                ["type": "reasoning", "summary": []],
                ["type": "message", "content": [["type": "output_text", "text": String(decoding: payload, as: UTF8.self)]]]
            ]])
        }
        func opportunity(_ id: String) -> [String: Any] {
            ["id": id, "title": "A specific manual pilot \(id)",
             "buyer": "A buyer role to investigate.", "pain": "An assumed recurring workflow problem.",
             "edge": "A stated skill could help.", "offer": "One manual sample; two hours; no software included.",
             "priceTest": "Currency unspecified. Ask buyers about budget before setting a price.",
             "testPlan": "Day 1: choose a buyer. Day 2: draft questions. Day 3: request interviews. Day 4: listen. Day 5: make a sample. Day 6: test an offer. Day 7: record results.",
             "successSignal": "Target: one buyer agrees to a paid pilot by Day 7; payment need is unproven.",
             "stopSignal": "Change the offer if five conversations show no recurring pain by Day 7.",
             "founderPitch": "I am testing a small manual pilot. May I show you a sample?",
             "buyerObjection": "AI simulation: Why would I pay? What would make this deliverable useful?",
             "outreachDraft": "I am exploring this workflow. May I show a proposed pilot? No worries if it is not useful."]
        }

        let items = (1...3).map { opportunity("idea-\($0)") }
        let payload = try data(["opportunities": items])
        let batch = try VentureAPI.parse(envelope(payload), statusCode: 200)
        check(batch.opportunities.count == 3 && batch.opportunities[2].id == "idea-3", "three complete hypotheses decoded")
        let bodyText = String(decoding: payload, as: UTF8.self)
        let split = bodyText.index(bodyText.startIndex, offsetBy: 77)
        let fragmented = try data(["status": "completed", "output": [["type": "message", "content": [
            ["type": "output_text", "text": String(bodyText[..<split])],
            ["type": "output_text", "text": String(bodyText[split...])]
        ]]]])
        check(try VentureAPI.parse(fragmented, statusCode: 200) == batch, "response text fragments combined")
        for count in [0, 1, 2, 4] {
            fails("wrong opportunity count \(count) rejected") {
                let wrong = (0..<count).map { opportunity("wrong-\($0)") }
                _ = try VentureAPI.parse(envelope(data(["opportunities": wrong])), statusCode: 200)
            }
        }
        fails("duplicate opportunity IDs rejected") {
            _ = try VentureAPI.parse(envelope(data(["opportunities": [items[0], items[0], items[2]]])), statusCode: 200)
        }
        for key in VentureAPI.opportunityKeys {
            var missing = items
            missing[0].removeValue(forKey: key)
            fails("required field \(key) enforced") {
                _ = try VentureAPI.parse(envelope(data(["opportunities": missing])), statusCode: 200)
            }
            var empty = items
            empty[1][key] = " \n\t"
            fails("blank field \(key) rejected") {
                _ = try VentureAPI.parse(envelope(data(["opportunities": empty])), statusCode: 200)
            }
        }
        var extra = items
        extra[0]["paidPilots"] = 30
        fails("AI cannot supply evidence") {
            _ = try VentureAPI.parse(envelope(data(["opportunities": extra])), statusCode: 200)
        }
        fails("extra root field rejected") {
            _ = try VentureAPI.parse(envelope(data(["opportunities": items, "research": "invented"])), statusCode: 200)
        }
        var wrongType = items
        wrongType[1]["offer"] = 3
        fails("non-string field rejected") {
            _ = try VentureAPI.parse(envelope(data(["opportunities": wrongType])), statusCode: 200)
        }
        var large = items
        large[0]["testPlan"] = String(repeating: "x", count: 2_501)
        fails("oversized field rejected") {
            _ = try VentureAPI.parse(envelope(data(["opportunities": large])), statusCode: 200)
        }
        fails("incomplete response rejected", contains: "stopped") {
            _ = try VentureAPI.parse(envelope(payload, status: "incomplete"), statusCode: 200)
        }
        fails("refusal explicit", contains: "different angle") {
            _ = try VentureAPI.parse(data(["status": "completed", "output": [["type": "message", "content": [["type": "refusal", "refusal": "Refused."]]]]]), statusCode: 200)
        }
        fails("missing output rejected") { _ = try VentureAPI.parse(data(["status": "completed"]), statusCode: 200) }
        fails("tool output cannot masquerade as assistant text") {
            _ = try VentureAPI.parse(data(["status": "completed", "output": [["type": "tool", "content": [["type": "output_text", "text": bodyText]]]]]), statusCode: 200)
        }
        fails("non-JSON model text rejected") { _ = try VentureAPI.parse(envelope(Data("a convincing sales pitch".utf8)), statusCode: 200) }
        fails("oversized response rejected") { _ = try VentureAPI.parse(Data(repeating: 32, count: 1_000_001), statusCode: 200) }
        for (status, message) in [(401, "rejected"), (403, "permission"), (404, "model"), (429, "rate limit"), (503, "temporarily"), (307, "HTTP 307")] {
            fails("HTTP \(status) has friendly error", contains: message) { _ = try VentureAPI.parse(Data(), statusCode: status) }
        }
        fails("quota separated from rate limiting", contains: "credits") {
            _ = try VentureAPI.parse(data(["error": ["code": "insufficient_quota", "message": "Never expose this server text"]]), statusCode: 429)
        }

        let context = try VentureAPI.validatedInput(profile: "  I can edit videos. \n", constraints: "  Two hours. ")
        check(context.0 == "I can edit videos." && context.1 == "Two hours.", "profile and constraints trimmed")
        check(try VentureAPI.validatedInput(profile: String(repeating: "é", count: 4_000), constraints: "").0.count == 4_000, "profile limit counts characters")
        fails("empty profile rejected") { _ = try VentureAPI.validatedInput(profile: " \n ", constraints: "A budget") }
        fails("overlong profile rejected") { _ = try VentureAPI.validatedInput(profile: String(repeating: "a", count: 4_001), constraints: "") }
        fails("overlong constraints rejected") { _ = try VentureAPI.validatedInput(profile: "Skills", constraints: String(repeating: "a", count: 1_501)) }

        let credential = "offline-fixture-never-send"
        let request = try VentureAPI.request(profile: "Video editing; can reach three cafe owners.", constraints: "Two hours weekly; no currency specified.", key: credential)
        let requestData = request.httpBody!
        let body = try JSONSerialization.jsonObject(with: requestData) as! [String: Any]
        check(request.url?.absoluteString == "https://api.openai.com/v1/responses" && request.httpMethod == "POST", "fixed HTTPS endpoint")
        check(request.value(forHTTPHeaderField: "Authorization") == "Bearer " + credential, "credential only in authorization header")
        check(!String(decoding: requestData, as: UTF8.self).contains(credential), "credential excluded from payload")
        check(request.timeoutInterval == 45, "bounded request duration")
        check(body["store"] as? Bool == false && body["max_output_tokens"] as? Int == 3_500, "explicit storage and output limits")
        check(body["model"] as? String == "gpt-4.1-mini", "selected supported model")
        check(body["tools"] == nil && body["previous_response_id"] == nil && body["conversation"] == nil, "no tools or prior chat context")
        let input = body["input"] as! [[String: Any]]
        let sent = try JSONSerialization.jsonObject(with: Data((input[0]["content"] as! String).utf8)) as! [String: String]
        check(Set(sent.keys) == ["profile", "constraints"], "only explicit profile and constraints leave app")
        let format = (body["text"] as! [String: Any])["format"] as! [String: Any]
        let schema = format["schema"] as! [String: Any]
        let properties = schema["properties"] as! [String: Any]
        let array = properties["opportunities"] as! [String: Any]
        let itemSchema = array["items"] as! [String: Any]
        check(format["type"] as? String == "json_schema" && format["strict"] as? Bool == true, "strict schema requested")
        check(schema["additionalProperties"] as? Bool == false && (schema["required"] as? [String]) == ["opportunities"], "root schema exact")
        check(array["minItems"] as? Int == 3 && array["maxItems"] as? Int == 3, "schema fixes opportunity count")
        check(itemSchema["additionalProperties"] as? Bool == false && Set(itemSchema["required"] as! [String]) == Set(VentureAPI.opportunityKeys), "every opportunity field required")
        let instructions = body["instructions"] as! String
        check(instructions.contains("NO research") && instructions.contains("currency is unspecified"), "unverified research and currency assumptions explicit")
        check(instructions.contains("revenue promises") && instructions.contains("simulation") && instructions.contains("Replies alone do not validate demand"), "hypotheses and simulated feedback distinguished from evidence")

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("orbit-venture-checks-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("nested/venture-lab.json")
        check(try VentureStore.load(from: file) == nil, "missing store starts empty")
        let oldEvidence = VentureEvidence(contacted: 4, replies: 2, paidPilots: 1, notes: "User-entered observation, not AI output.")
        let saved = VentureSnapshot(version: 1, profile: "Editable profile", constraints: "Two hours", batch: batch,
                                    selectedID: "idea-2", evidence: ["older-local-id": oldEvidence],
                                    batchProfile: "Actual generation profile", batchConstraints: "Original constraints")
        try VentureStore.save(saved, to: file)
        check(try VentureStore.load(from: file) == saved, "atomic store roundtrip")
        let lab = VentureLab(storageURL: file)
        check(lab.profile == "Editable profile" && lab.batch == batch && lab.selectedOpportunity?.id == "idea-2", "UI model restores profile, batch and selection")
        check(lab.evidence["older-local-id"] == oldEvidence, "older evidence survives loading a new batch")
        check(lab.history.count == 1 && lab.history[0].batch == batch && lab.activeRunID == lab.history[0].id, "legacy batch migrates into complete run history")
        lab.profile = "Updated skill profile"
        lab.constraints = "One hour"
        lab.selectedID = "idea-3"
        let reloaded = VentureLab(storageURL: file)
        check(reloaded.profile == "Updated skill profile" && reloaded.constraints == "One hour" && reloaded.selectedID == "idea-3", "profile, constraints and selection auto-save")
        check(lab.saveEvidence(for: "idea-3", contacted: 10, replies: 4, paidPilots: 1, notes: "Paid once for a scoped pilot."), "valid observations save")
        check(lab.evidence["older-local-id"] == oldEvidence, "recording evidence preserves previous generations")
        let evidenceBefore = lab.evidence
        for entry in [VentureEvidence(contacted: -1), VentureEvidence(contacted: 2, replies: 3),
                      VentureEvidence(contacted: 3, replies: 1, paidPilots: 2), VentureEvidence(contacted: 100_001),
                      VentureEvidence(contacted: 3, replies: -1), VentureEvidence(contacted: 3, replies: 1, paidPilots: -1)] {
            check(!lab.saveEvidence(for: "idea-3", contacted: entry.contacted, replies: entry.replies, paidPilots: entry.paidPilots, notes: ""), "impossible count rejected")
            check(lab.evidence == evidenceBefore, "invalid observations never replace saved evidence")
        }
        check(!lab.saveEvidence(for: "invented-model-id", contacted: 1, replies: 1, paidPilots: 1, notes: ""), "unknown idea cannot receive evidence")
        check(!lab.saveEvidence(for: "idea-3", contacted: 1, replies: 1, paidPilots: 1, notes: String(repeating: "a", count: 3_001)), "notes limit enforced")
        let latest = try VentureStore.load(from: file)!
        check(latest.evidence == evidenceBefore, "failed evidence updates never reach disk")
        let export = lab.exportBrief(for: batch.opportunities[2])
        check(export.contains("UNVERIFIED BUSINESS HYPOTHESIS") && export.contains("SIMULATION") && export.contains("UNSENT DRAFT"), "export distinguishes invented hypotheses and unsent drafts")
        check(export.contains("Actual generation profile") && !export.contains("Updated skill profile"), "export uses inputs attached to batch, not later edits")
        check(export.contains("People contacted: 10") && export.contains("Buyers who paid for a pilot: 1"), "export includes manual evidence")
        let diskText = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        check(!export.contains(credential) && !diskText.contains(credential), "export and disk contain no API credential")
        lab.profile = String(repeating: "a", count: 4_001)
        check(lab.errorMessage?.contains("4,000") == true, "oversized edit shows error")
        check(try VentureStore.load(from: file)?.profile == latest.profile, "oversized edit does not corrupt saved profile")
        lab.profile = "Valid again"

        let secondPayload = try data(["opportunities": (1...3).map { opportunity("new-\($0)") }])
        let secondBatch = try VentureAPI.parse(envelope(secondPayload), statusCode: 200)
        let firstRun = lab.history[0]
        let secondRun = VentureRun(id: "second-run", createdAt: Date(), batch: secondBatch,
                                   profile: "Second generation inputs", constraints: "Different constraints", selectedID: "new-2")
        let historyFile = folder.appendingPathComponent("history.json")
        let historySnapshot = VentureSnapshot(version: 1, profile: "Unsent editable draft", constraints: "Draft constraints",
                                              batch: secondBatch, selectedID: "new-2", evidence: evidenceBefore,
                                              batchProfile: secondRun.profile, batchConstraints: secondRun.constraints,
                                              history: [secondRun, firstRun], activeRunID: secondRun.id)
        try VentureStore.save(historySnapshot, to: historyFile)
        let historical = VentureLab(storageURL: historyFile)
        check(historical.history.count == 2 && historical.activeRunID == "second-run", "complete multiple runs restore")
        historical.selectRun(firstRun.id)
        check(historical.batch == batch && historical.selectedID == "idea-3", "switching history restores batch and previous selection")
        check(historical.profile == "Unsent editable draft", "history navigation preserves new profile draft")
        check(historical.evidence["idea-3"] == evidenceBefore["idea-3"], "prior idea evidence accessible after history selection")
        check(historical.exportBrief(for: batch.opportunities[2]).contains("Actual generation profile"), "historical export uses original inputs")
        historical.selectedID = "idea-1"
        historical.selectRun(secondRun.id)
        historical.selectRun(firstRun.id)
        check(historical.selectedID == "idea-1", "each run remembers its own selected opportunity")
        let historyReload = VentureLab(storageURL: historyFile)
        check(historyReload.activeRunID == firstRun.id && historyReload.selectedID == "idea-1" && historyReload.history.count == 2, "history navigation and selection persist across launch")
        check(historical.exportBrief(for: secondBatch.opportunities[0]).contains("Second generation inputs"), "export resolves another run's original inputs by opportunity identity")
        historical.selectRun("not-a-run")
        check(historical.activeRunID == firstRun.id && historical.errorMessage?.contains("unavailable") == true, "missing run cannot erase current results")
        let duplicateHistory = VentureSnapshot(version: 1, profile: "Draft", constraints: "", batch: batch, selectedID: firstRun.selectedID,
                                               evidence: evidenceBefore, batchProfile: firstRun.profile, batchConstraints: firstRun.constraints,
                                               history: [firstRun, firstRun], activeRunID: firstRun.id)
        fails("duplicate run identities rejected") { try duplicateHistory.validate() }

        let corrupt = Data("{this is the user's unreadable saved file".utf8)
        try corrupt.write(to: file, options: .atomic)
        check(!lab.saveEvidence(for: "idea-3", contacted: 10, replies: 5, paidPilots: 2, notes: "Should not overwrite unreadable data"), "corruption after launch blocks saves")
        check(try Data(contentsOf: file) == corrupt && lab.evidence == evidenceBefore, "corruption preserved and in-memory evidence unchanged")
        let blocked = VentureLab(storageURL: file)
        check(blocked.errorMessage?.contains("preserved") == true && blocked.batch == nil, "corrupt file clearly reported on launch")
        blocked.profile = "A valid fresh profile"
        check(try Data(contentsOf: file) == corrupt, "editing after corrupt load cannot silently overwrite data")
        await blocked.generate()
        check(!blocked.isGenerating && blocked.errorMessage?.contains("preserved") == true, "corrupt storage rejected before API or Keychain work")
        fails("direct store writes cannot overwrite corrupt data") { try VentureStore.save(saved, to: file) }
        check(try Data(contentsOf: file) == corrupt, "direct write preserves corrupt original")
        let empty = VentureLab(storageURL: folder.appendingPathComponent("empty.json"))
        await empty.generate()
        check(!empty.isGenerating && empty.errorMessage?.contains("skills") == true, "empty profile rejected before API or Keychain work")
        empty.dismissError()
        empty.cancel()
        check(empty.errorMessage == nil && !empty.isGenerating && empty.batch == nil, "dismiss and idle cancellation are safe")
        print("PASS: \(cases) Venture Lab offline request, schema, parsing, input, evidence and persistence checks. No network or Keychain access.")
    }
}
