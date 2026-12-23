import Foundation

// 本地短进程，只输出预定义状态，不执行输入命令，不转发提示词、源码或日志。
private func classify(_ data: Data, before: Bool) -> String {
    guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "" }
    let call = json["toolCall"] as? [String: Any]
    let name = (json["tool_name"] ?? call?["name"]) as? String ?? ""
    let args = (json["tool_input"] ?? call?["args"]) as? [String: Any]
    if ["apply_patch", "write_file", "edit_file", "Edit", "Write", "replace_file_content",
        "multi_replace_file_content", "write_to_file"].contains(name) {
        return before ? "coding" : "resume"
    }
    if ["read_file", "view_file", "Read", "grep_search", "list_dir"].contains(name) {
        return before ? "reading" : "resume"
    }
    guard ["Bash", "exec_command", "run_command"].contains(name),
          let command = (args?["command"] ?? args?["cmd"] ?? args?["CommandLine"]) as? String else {
        return before ? "" : "resume"
    }

    // 不猜测复合命令中哪一步产生了退出码。
    guard command.rangeOfCharacter(from: CharacterSet(charactersIn: ";&|$<>\u{60}\\\n\r")) == nil else {
        return before ? "" : "resume"
    }
    let words = command.split(whereSeparator: \.isWhitespace).map(String.init)
    guard let first = words.first else { return "" }
    let tool = (first as NSString).lastPathComponent
    let argsList = Array(words.dropFirst())
    let testing: Bool
    switch tool {
    case "pytest", "test.sh": testing = true
    case "python", "python3": testing = argsList.starts(with: ["-m", "pytest"]) || argsList.starts(with: ["-m", "unittest"])
    case "swift", "cargo", "go", "npm", "yarn", "pnpm", "bun": testing = argsList.first == "test"
    case "xcodebuild": testing = argsList.contains("test")
    case "sh", "bash": testing = argsList.first.map { ($0 as NSString).lastPathComponent == "test.sh" } ?? false
    default: testing = false
    }
    guard testing else {
        if before && ["cat", "head", "tail", "rg", "less"].contains(tool) { return "reading" }
        return before ? "" : "resume"
    }
    if before { return "testing" }

    // 只信明确的进程状态。普通输出、Stop、自然语言均不能证明测试通过。
    if let error = json["error"] as? String, !error.isEmpty { return "error" }
    let result = json["tool_response"] as? [String: Any]
    let metadata = result?["metadata"] as? [String: Any]
    let raw = result?["exit_code"] ?? result?["exitCode"] ?? metadata?["exit_code"]
    if let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
       let code = Int(number.stringValue), code >= 0 {
        return code == 0 ? "success" : "error"
    }
    return "testEnded"
}

let input = FileHandle.standardInput
let limit = 1_048_576
var payload = Data()
while let part = try? input.read(upToCount: 65536), !part.isEmpty {
    if payload.count <= limit { payload.append(part) }
}
if payload.count <= limit {
    print(classify(payload, before: CommandLine.arguments.dropFirst().first == "pre"))
}

