import Foundation

/// Splits a SQL script into individual statements.
///
/// The app no longer ships the `psql` client, so migration files and backups
/// are executed through PostgresNIO's extended query protocol, which only
/// accepts one statement at a time. The splitter keeps semicolons inside
/// strings, identifiers, comments and dollar-quoted blocks intact.
public enum SQLScript {
    public static func split(_ script: String) -> [String] {
        let characters = Array(script)
        var statements: [String] = []
        var current = ""
        var index = 0

        func flush() {
            let statement = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if containsSQL(statement) {
                statements.append(statement)
            }
            current = ""
        }

        while index < characters.count {
            let character = characters[index]

            if character == "-", index + 1 < characters.count, characters[index + 1] == "-" {
                while index < characters.count, characters[index] != "\n" {
                    current.append(characters[index])
                    index += 1
                }
                continue
            }

            if character == "/", index + 1 < characters.count, characters[index + 1] == "*" {
                current.append(contentsOf: ["/", "*"])
                index += 2
                while index < characters.count {
                    if characters[index] == "*", index + 1 < characters.count, characters[index + 1] == "/" {
                        current.append(contentsOf: ["*", "/"])
                        index += 2
                        break
                    }
                    current.append(characters[index])
                    index += 1
                }
                continue
            }

            if character == "'" || character == "\"" {
                let quote = character
                current.append(quote)
                index += 1
                while index < characters.count {
                    let value = characters[index]
                    current.append(value)
                    index += 1
                    if value == quote {
                        if index < characters.count, characters[index] == quote {
                            current.append(characters[index])
                            index += 1
                        } else {
                            break
                        }
                    }
                }
                continue
            }

            if character == "$", let tag = dollarTag(at: index, in: characters) {
                let tagCharacters = Array(tag)
                current.append(contentsOf: tagCharacters)
                index += tagCharacters.count
                while index < characters.count {
                    if hasPrefix(characters, at: index, tagCharacters) {
                        current.append(contentsOf: tagCharacters)
                        index += tagCharacters.count
                        break
                    }
                    current.append(characters[index])
                    index += 1
                }
                continue
            }

            if character == ";" {
                flush()
                index += 1
                continue
            }

            current.append(character)
            index += 1
        }

        flush()
        return statements
    }

    /// Returns the `$tag$` opener at `index`, if there is one.
    private static func dollarTag(at index: Int, in characters: [Character]) -> String? {
        var cursor = index + 1
        while cursor < characters.count, characters[cursor] != "$" {
            let value = characters[cursor]
            guard value.isLetter || value.isNumber || value == "_" else { return nil }
            cursor += 1
        }
        guard cursor < characters.count, characters[cursor] == "$" else { return nil }
        return String(characters[index...cursor])
    }

    private static func hasPrefix(_ characters: [Character], at index: Int, _ prefix: [Character]) -> Bool {
        guard index + prefix.count <= characters.count else { return false }
        for offset in 0..<prefix.count where characters[index + offset] != prefix[offset] {
            return false
        }
        return true
    }

    /// A segment made only of comments and whitespace produces an "empty
    /// query" error in PostgreSQL, so it is dropped.
    private static func containsSQL(_ statement: String) -> Bool {
        for line in statement.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("--") { continue }
            return true
        }
        return false
    }
}
