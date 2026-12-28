import Foundation

// MARK: - Formel-Auswerter

/// Gründe, warum eine Formel keinen Messwert liefert.
enum FormulaError: Error, Equatable, Sendable {
    case empty
    case tooLong
    case tooDeep
    case unexpectedCharacter(String)
    case unexpectedEnd
    case missingByte(String)
    case divisionByZero
    case notFinite

    var message: String {
        switch self {
        case .empty: return tr(.formulaEmpty)
        case .tooLong: return tr(.formulaTooLong)
        case .tooDeep: return tr(.formulaTooDeep)
        case .unexpectedCharacter(let text): return tr(.formulaCharacter(text))
        case .unexpectedEnd: return tr(.formulaEnd)
        case .missingByte(let name): return tr(.formulaByte(name))
        case .divisionByZero: return tr(.formulaDivision)
        case .notFinite: return tr(.formulaNotFinite)
        }
    }
}

/// Deterministischer Recursive-Descent-Auswerter für die Datenbytes `A` bis `Z`, Dezimalzahlen,
/// `+ - * /` und Klammern. Er wirft keine Ausnahmen und kann nicht abstürzen.
///
/// ausdruck = term { ("+" | "-") term }
/// term     = faktor { ("*" | "/") faktor }
/// faktor   = ["+" | "-"] faktor | zahl | variable | "(" ausdruck ")"
struct FormulaEvaluator {
    private static let maximumLength = 200
    private static let maximumDepth = 32
    /// `A` = erstes Datenbyte, `Z` = 26. Fehlt ein Byte in der Antwort, gibt es `missingByte`.
    private static let variableNames = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")

    private let characters: [Character]
    private let values: [Double]
    /// Nur beim Prüfen der Schreibweise: Variablen gelten als 1, Division durch 0 ist erlaubt.
    private let isSyntaxCheck: Bool
    private var position = 0
    private var depth = 0

    private init(formula: String, values: [Double], isSyntaxCheck: Bool) {
        characters = Array(formula.uppercased().filter { !$0.isWhitespace })
        self.values = values
        self.isSyntaxCheck = isSyntaxCheck
    }

    /// `values` sind die Datenbytes `A`, `B`, … als Zahlen.
    static func evaluate(_ formula: String, values: [Double]) -> Result<Double, FormulaError> {
        var evaluator = FormulaEvaluator(formula: formula, values: values, isSyntaxCheck: false)
        return evaluator.run()
    }

    /// `nil`, wenn die Schreibweise stimmt.
    static func syntaxError(in formula: String) -> FormulaError? {
        var evaluator = FormulaEvaluator(formula: formula, values: [], isSyntaxCheck: true)
        switch evaluator.run() {
        case .success: return nil
        case .failure(let error): return error
        }
    }

    private mutating func run() -> Result<Double, FormulaError> {
        guard !characters.isEmpty else { return .failure(.empty) }
        guard characters.count <= Self.maximumLength else { return .failure(.tooLong) }
        do {
            let value = try expression()
            if let rest = current {
                return .failure(.unexpectedCharacter(String(rest)))
            }
            guard value.isFinite else { return .failure(.notFinite) }
            return .success(value)
        } catch let error as FormulaError {
            return .failure(error)
        } catch {
            return .failure(.notFinite)
        }
    }

    private var current: Character? {
        position < characters.count ? characters[position] : nil
    }

    private mutating func expression() throws -> Double {
        var value = try term()
        while let symbol = current, symbol == "+" || symbol == "-" {
            position += 1
            let right = try term()
            value = symbol == "+" ? value + right : value - right
        }
        return value
    }

    private mutating func term() throws -> Double {
        var value = try factor()
        while let symbol = current, symbol == "*" || symbol == "/" {
            position += 1
            let right = try factor()
            if symbol == "*" {
                value *= right
            } else if right != 0 {
                value /= right
            } else if !isSyntaxCheck {
                throw FormulaError.divisionByZero
            }
        }
        return value
    }

    private mutating func factor() throws -> Double {
        depth += 1
        defer { depth -= 1 }
        guard depth <= Self.maximumDepth else { throw FormulaError.tooDeep }
        guard let symbol = current else { throw FormulaError.unexpectedEnd }

        if symbol == "-" {
            position += 1
            return -(try factor())
        }
        if symbol == "+" {
            position += 1
            return try factor()
        }
        if symbol == "(" {
            position += 1
            let value = try expression()
            guard current == ")" else {
                if let other = current { throw FormulaError.unexpectedCharacter(String(other)) }
                throw FormulaError.unexpectedEnd
            }
            position += 1
            return value
        }
        if let index = Self.variableNames.firstIndex(of: symbol) {
            position += 1
            if isSyntaxCheck { return 1 }
            guard values.indices.contains(index) else { throw FormulaError.missingByte(String(symbol)) }
            return values[index]
        }
        return try number()
    }

    private mutating func number() throws -> Double {
        var text = ""
        while let symbol = current, "0123456789.,".contains(symbol) {
            text.append(symbol == "," ? "." : symbol)
            position += 1
        }
        if text.isEmpty {
            throw FormulaError.unexpectedCharacter(current.map { String($0) } ?? "")
        }
        guard let value = Double(text) else { throw FormulaError.unexpectedCharacter(text) }
        return value
    }
}
