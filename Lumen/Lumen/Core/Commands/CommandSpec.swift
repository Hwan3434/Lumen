import Foundation

/// 명령 하나의 이름, 인자, 도움말. CLI는 이것으로 인자를 풀고 `lumen help`를 만들고,
/// 기능은 같은 값을 `FeatureCommand`에 담아 처리 코드와 짝짓는다. 앱이 꺼져 있어도 CLI가 읽으므로 데이터만 둔다.
nonisolated struct CommandSpec: Equatable, Sendable {
    /// 자리로 받는 인자.
    struct Argument: Equatable, Sendable {
        /// 요청의 `arguments` 키.
        let name: String
        /// 도움말에 보일 이름(`id`, `글`).
        let label: String
        var isOptional = false
        /// 빠지면 표준 입력에서 읽는다. 긴 글과 따옴표가 섞인 글을 넘기는 길이다.
        var readsStdin = false
        /// 마지막 인자일 때 남은 낱말을 띄어쓰기로 이어 모두 받는다(`clipboard search 송장 번호`).
        /// 아니면 남은 낱말은 쓰는 법 오류다(`notes read 17 18`을 id 하나로 붙이지 않는다).
        var takesRest = false
    }

    /// `--이름 값`이나 `--이름=값`으로 받는 옵션.
    struct Option: Equatable, Sendable {
        /// 요청의 `arguments` 키이자 `--` 뒤의 이름.
        let name: String
        let label: String
        var isOptional = false
        /// `2026-12-10` 모양만 받는다. "내일" 같은 말은 풀이가 틀리면 엉뚱한 날이 되므로 받지 않는다.
        var isDate = false
        /// 값 없이 이름만 쓰는 켜기 옵션(`--check`). 주면 값이 `"true"`다.
        var isFlag = false
    }

    /// `notes.list`처럼 낱말을 점으로 잇는다. 요청의 `command`다.
    let name: String
    var arguments: [Argument] = []
    var options: [Option] = []
    /// 도움말 한 줄(해요체).
    let summary: String
    let example: String

    /// 터미널에서 치는 낱말(`notes`, `list`).
    var words: [String] { name.split(separator: ".").map(String.init) }

    /// `lumen notes append <id> [글]` 모양의 쓰는 법.
    var usage: String {
        var parts = ["lumen"] + words
        for argument in arguments {
            parts.append(argument.isOptional || argument.readsStdin ? "[\(argument.label)]" : "<\(argument.label)>")
        }
        for option in options {
            let part = option.isFlag ? "--\(option.name)" : "--\(option.name) <\(option.label)>"
            parts.append(option.isOptional ? "[\(part)]" : part)
        }
        return parts.joined(separator: " ")
    }
}
