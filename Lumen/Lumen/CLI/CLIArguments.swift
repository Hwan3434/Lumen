import Foundation

/// `lumen` 뒤의 낱말을 풀어 할 일로 바꾼다. 앱에 닿지 않는 순수 함수다.
nonisolated enum CLIArguments {
    enum Action: Equatable {
        case help
        case version(json: Bool)
        case send(CommandRequest, json: Bool)
    }

    /// 쓰는 법이 틀렸다. 종료 코드 2로 끝난다.
    struct UsageError: Error, Equatable {
        let message: String
    }

    /// - Parameters:
    ///   - words: 프로그램 이름을 뺀 인자.
    ///   - readStdin: 표준 입력 전체. 터미널이 붙어 있어 읽을 것이 없으면 nil.
    static func parse(_ words: [String], specs: [CommandSpec], readStdin: () -> String?) -> Result<Action, UsageError> {
        // `--` 뒤는 글 그대로다(`lumen notes new -- --json을 쓰는 법`). 옵션은 그 앞에서만 찾는다.
        let end = words.firstIndex(of: "--") ?? words.endIndex
        let json = words[..<end].contains("--json")
        let words = words[..<end].filter { $0 != "--json" } + words[end...]
        guard let first = words.first else {
            return .failure(UsageError(message: "명령이 빠졌어요. 쓰는 법은 lumen help로 볼 수 있어요"))
        }
        switch first {
        case "help", "--help", "-h": return .success(.help)
        case "version", "--version": return .success(.version(json: json))
        default: break
        }

        // 낱말이 가장 많이 맞는 명령을 고른다.
        let matched = specs
            .filter { words.starts(with: $0.words) }
            .max { $0.words.count < $1.words.count }
        guard let spec = matched else {
            let siblings = specs.filter { $0.words.first == first }.compactMap { $0.words.dropFirst().first }
            if siblings.isEmpty {
                return .failure(UsageError(message: "모르는 명령이에요: \(first). 쓰는 법은 lumen help로 볼 수 있어요"))
            }
            return .failure(UsageError(message: "\(first) 다음에 올 명령을 골라 주세요: \(siblings.joined(separator: ", "))"))
        }
        do {
            let arguments = try parseArguments(Array(words.dropFirst(spec.words.count)), spec: spec, readStdin: readStdin)
            return .success(.send(CommandRequest(command: spec.name, arguments: arguments), json: json))
        } catch let error as UsageError {
            return .failure(UsageError(message: "\(error.message)\n쓰는 법: \(spec.usage)"))
        } catch {
            return .failure(UsageError(message: "\(error)"))
        }
    }

    private static func parseArguments(_ words: [String], spec: CommandSpec, readStdin: () -> String?) throws -> [String: String] {
        var result: [String: String] = [:]
        var positionals: [String] = []
        var index = 0
        while index < words.count {
            let word = words[index]
            index += 1
            if word == "--" {
                positionals += words[index...]
                break
            }
            guard word.hasPrefix("--"), word.count > 2 else {
                positionals.append(word)
                continue
            }
            let body = word.dropFirst(2)
            let equals = body.firstIndex(of: "=")
            let name = String(equals.map { body[..<$0] } ?? body)
            guard let option = spec.options.first(where: { $0.name == name }) else {
                throw UsageError(message: "모르는 옵션이에요: --\(name)")
            }
            let value: String
            if let equals {
                value = String(body[body.index(after: equals)...])
            } else {
                guard index < words.count else { throw UsageError(message: "--\(name) 뒤에 값을 넣어 주세요") }
                value = words[index]
                index += 1
            }
            if option.isDate, !isDay(value) {
                throw UsageError(message: "--\(name)의 날짜는 2026-12-10 모양으로 써 주세요: \(value)")
            }
            result[option.name] = value
        }

        for option in spec.options where !option.isOptional && result[option.name] == nil {
            throw UsageError(message: "--\(option.name) 옵션이 빠졌어요")
        }

        for (position, argument) in spec.arguments.enumerated() {
            let isLast = position == spec.arguments.count - 1
            if position < positionals.count {
                result[argument.name] = isLast && argument.takesRest
                    ? positionals[position...].joined(separator: " ")
                    : positionals[position]
            } else if argument.readsStdin {
                guard let text = readStdin() else {
                    throw UsageError(message: "\(argument.label) 인자를 주거나 표준 입력으로 넘겨 주세요")
                }
                result[argument.name] = text
            } else if !argument.isOptional {
                throw UsageError(message: "\(argument.label) 인자가 빠졌어요")
            }
        }
        if positionals.count > spec.arguments.count, !(spec.arguments.last?.takesRest ?? false) {
            let extra = positionals[spec.arguments.count...].joined(separator: " ")
            throw UsageError(message: spec.arguments.isEmpty
                ? "이 명령은 인자를 받지 않아요: \(extra)"
                : "인자가 너무 많아요: \(extra)")
        }
        return result
    }

    /// `2026-12-10` 모양이고 달력에 있는 날인지.
    static func isDay(_ text: String) -> Bool {
        guard text.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil,
              let date = DateParsers.ymd.date(from: text)
        else { return false }
        // DateFormatter는 2026-13-40 같은 날을 넘겨 읽는다. 다시 써서 같아야 있는 날이다.
        return DateParsers.ymd.string(from: date) == text
    }
}
