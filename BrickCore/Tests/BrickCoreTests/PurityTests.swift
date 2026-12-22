import Foundation
import Testing

/// Guards the engineering rules on BrickCore's own sources: no imports at all,
/// no floating-point types and no decimal literals. It reads the source text, so
/// it can't see a floating-point value whose type is only inferred, such as the
/// result of dividing one `Duration` by another.
@Suite struct PurityTests {
    static let importPattern = #"\bimport\b"#
    static let floatTypePattern = #"\b(CGFloat|Double|Float(16|32|64|80)?|FloatLiteralType|(Binary)?FloatingPoint)\b"#
    /// `1.5`, `1e3`, `1.5e-3` and hex floats such as `0x1p3`, but not ranges
    /// (`0..<9`), tuple members (`$0.1`, `pair.0.1`) or hex integers (`0x1E5`).
    static let decimalPattern = #"(?<![\w.$])([0-9][0-9_]*(\.[0-9]|[eE][+-]?[0-9])|0x[0-9a-fA-F_]+(\.[0-9a-fA-F_]+)?[pP])"#

    /// The code in Swift source text: comments and string contents are left out,
    /// and code inside `\( )` in a string is kept.
    static func code(in text: String) -> String {
        let s = Array(text)
        let special: Set<Character> = ["/", "\"", "#", "(", ")"]
        var out = "", i = 0

        func at(_ token: String) -> Bool {
            let t = Array(token)
            return i + t.count <= s.count && s[i..<(i + t.count)].elementsEqual(t)
        }

        func skipBlockComment() {
            var depth = 0
            repeat {
                if at("/*") { depth += 1; i += 2 } else if at("*/") { depth -= 1; i += 2 } else { i += 1 }
            } while depth > 0 && i < s.count
        }

        /// At an opening quote, after `hashes` number signs.
        func skipString(hashes: Int) {
            let pounds = String(repeating: "#", count: hashes)
            let quote = at("\"\"\"") ? "\"\"\"" : "\""
            i += quote.count
            while i < s.count {
                if at(quote + pounds) { i += quote.count + hashes; return }
                if at("\\" + pounds) {
                    i += 1 + hashes
                    if at("(") { i += 1; out += " ("; scan(untilParenthesis: true); out += ") " } else { i += 1 }
                } else {
                    i += 1
                }
            }
        }

        func scan(untilParenthesis: Bool) {
            var depth = 0
            while i < s.count {
                if !special.contains(s[i]) { // ordinary code, by far the most common
                    out.append(s[i])
                    i += 1
                } else if at("//") {
                    while i < s.count, !s[i].isNewline { i += 1 }
                } else if at("/*") {
                    skipBlockComment()
                    out += " "
                } else if s[i] == "\"" {
                    skipString(hashes: 0)
                    out += " "
                } else if s[i] == "#", let quote = s[i...].firstIndex(where: { $0 != "#" }), s[quote] == "\"" {
                    let hashes = quote - i
                    i = quote
                    skipString(hashes: hashes)
                    out += " "
                } else {
                    if untilParenthesis {
                        if s[i] == "(" { depth += 1 }
                        if s[i] == ")" {
                            if depth == 0 { i += 1; return }
                            depth -= 1
                        }
                    }
                    out.append(s[i])
                    i += 1
                }
            }
        }

        scan(untilParenthesis: false)
        return out
    }

    static func matches(_ pattern: String, in code: String) -> [String] {
        code.split(whereSeparator: \.isNewline).map(String.init)
            .filter { $0.range(of: pattern, options: .regularExpression) != nil }
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// The code of every BrickCore source file, subfolders included.
    static func sources() throws -> [(name: String, code: String)] {
        let sourcesDir = URL(filePath: #filePath)
            .deletingLastPathComponent() // BrickCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // package root
            .appending(path: "Sources/BrickCore")
        let files = try FileManager.default.subpathsOfDirectory(atPath: sourcesDir.path)
            .filter { $0.hasSuffix(".swift") }
            .sorted()
        return try files.map { ($0, code(in: try String(contentsOf: sourcesDir.appending(path: $0), encoding: .utf8))) }
    }

    @Test func foundSources() throws {
        #expect(try Self.sources().count > 0)
    }

    @Test func noForbiddenImports() throws {
        // The check itself: it must catch these and leave those alone.
        for bad in ["import Foundation", "@testable import Foo", "public import struct Foo.Bar", "/* a */ import Darwin"] {
            #expect(!Self.matches(Self.importPattern, in: Self.code(in: bad)).isEmpty, "missed: \(bad)")
        }
        for fine in ["// import Foundation", "/* a /* b */ import C */", "let s = \"import Foundation\"", "let important = 1"] {
            #expect(Self.matches(Self.importPattern, in: Self.code(in: fine)).isEmpty, "wrongly caught: \(fine)")
        }

        for (name, code) in try Self.sources() {
            let found = Self.matches(Self.importPattern, in: code)
            #expect(found.isEmpty, "\(name) imports something: \(found)")
        }
    }

    @Test func noFloatingPointTypes() throws {
        // The check itself: it must catch these and leave those alone.
        let types = ["Float", "Double", "CGFloat", "Float16", "Float32", "Float64", "Float80"].map { "let x: \($0)" }
        for bad in types + [#"let s = "\(Double(n))""#, "let s = \"a // b\"; let d: Double"] {
            #expect(!Self.matches(Self.floatTypePattern, in: Self.code(in: bad)).isEmpty, "missed: \(bad)")
        }
        for bad in ["let x = 1.5", "let x = 1_000.25", "let x = 1e3", "let x = 2E-3", "let x = 0x1p3", "let x = -0.5", #"let s = "\(n * 0.5)""#] {
            #expect(!Self.matches(Self.decimalPattern, in: Self.code(in: bad)).isEmpty, "missed: \(bad)")
        }
        for fine in ["// a Double, 1.5", "/* 1.5\n Double */", #"let s = "1.5 Double""#, ##"let s = #"a "1.5" Double"#"##,
                     "let s = \"\"\"\n 1.5 \"Double\"\n \"\"\"", "0..<9", "1...3", "$0.0 < $1.0", "pair.0.1", "0x1E5", "1_000", "doubleHit(Doubled)"] {
            let code = Self.code(in: fine)
            #expect((Self.matches(Self.floatTypePattern, in: code) + Self.matches(Self.decimalPattern, in: code)).isEmpty, "wrongly caught: \(fine)")
        }

        for (name, code) in try Self.sources() {
            let types = Self.matches(Self.floatTypePattern, in: code)
            #expect(types.isEmpty, "\(name) uses a floating-point type: \(types)")
            let decimals = Self.matches(Self.decimalPattern, in: code)
            #expect(decimals.isEmpty, "\(name) has a decimal literal: \(decimals)")
        }
    }
}
