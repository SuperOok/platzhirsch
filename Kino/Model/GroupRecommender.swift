import Foundation

/// Vorschlag zusammenhängender Plätze in einer Reihe für eine Gruppe.
nonisolated struct GroupSuggestion: Identifiable, Equatable {
    let seats: [SeatPosition]
    /// Geschätzte Durchschnittsnote der Plätze (1…5).
    let score: Double
    /// Wie viele der Plätze tatsächlich bewertet sind.
    let ratedCount: Int

    var id: String { seats.map(\.key).joined(separator: ",") }
    var row: Int { seats.first?.row ?? 0 }
}

/// Sucht die besten nebeneinanderliegenden Plätze für eine Gruppe.
///
/// Bewertete Plätze zählen mit ihrer Note. Unbewertete Plätze werden aus bewerteten
/// Nachbarplätzen geschätzt (näher = stärker gewichtet) und, wo keine in der Nähe liegen,
/// aus der Lage im Saal: etwa zwei Drittel nach hinten und mittig gilt als guter Platz.
/// Gänge und Lücken unterbrechen eine Gruppe.
nonisolated enum GroupRecommender {
    static func suggestions(layout: HallLayout, scores: [SeatPosition: Double],
                            size: Int, limit: Int = 3) -> [GroupSuggestion] {
        guard size >= 1, layout.rows > 0, layout.columns > 0 else { return [] }
        let rated = Array(scores)

        func estimate(_ p: SeatPosition) -> Double {
            if let known = scores[p] { return known }
            let idealRow = Double(layout.rows - 1) * 0.65
            let center = Double(layout.columns - 1) / 2
            let rowOff = abs(Double(p.row) - idealRow) / Double(max(1, layout.rows))
            let colOff = abs(Double(p.column) - center) / Double(max(1, layout.columns))
            let base = min(5, max(1, 3.6 - 2.0 * rowOff - 2.4 * colOff))

            var weight = 0.0, sum = 0.0
            for (q, value) in rated {
                let dr = Double(q.row - p.row), dc = Double(q.column - p.column) * 0.7
                let d2 = dr * dr + dc * dc
                guard d2 <= 9 else { continue }
                let w = 1 / d2
                weight += w
                sum += w * value
            }
            let priorWeight = 0.5
            return (sum + base * priorWeight) / (weight + priorWeight)
        }

        var candidates: [GroupSuggestion] = []
        for row in 0..<layout.rows {
            var run: [SeatPosition] = []
            func evaluateRun() {
                guard run.count >= size else { return }
                for start in 0...(run.count - size) {
                    let block = Array(run[start..<(start + size)])
                    let values = block.map(estimate)
                    var score = values.reduce(0, +) / Double(size)
                    let ratedCount = block.filter { scores[$0] != nil }.count
                    // Bekannte Noten sind verlässlicher als Schätzungen.
                    score -= 0.15 * Double(size - ratedCount) / Double(size)
                    // Zu zweit auf einem Love Seat: kleiner Bonus.
                    if size == 2, block.allSatisfy({ layout.kinds(at: $0).contains(.loveSeat) }) { score += 0.3 }
                    candidates.append(GroupSuggestion(seats: block, score: min(5, score), ratedCount: ratedCount))
                }
            }
            for column in 0..<layout.columns {
                let p = SeatPosition(row: row, column: column)
                if layout.isSeat(p) {
                    run.append(p)
                } else {
                    evaluateRun()
                    run = []
                }
            }
            evaluateRun()
        }

        // Beste zuerst, nur überschneidungsfreie Vorschläge.
        var result: [GroupSuggestion] = []
        var taken = Set<SeatPosition>()
        for candidate in candidates.sorted(by: { $0.score > $1.score }) {
            guard candidate.seats.allSatisfy({ !taken.contains($0) }) else { continue }
            result.append(candidate)
            taken.formUnion(candidate.seats)
            if result.count == limit { break }
        }
        return result
    }
}

extension HallLayout {
    /// Kurzbeschreibung mehrerer Plätze, z. B. „Reihe 9 · Platz 5–8“.
    nonisolated func seatsText(_ seats: [SeatPosition]) -> String {
        let sorted = seats.sorted { ($0.row, $0.column) < ($1.row, $1.column) }
        guard let first = sorted.first else { return "" }
        if sorted.allSatisfy({ $0.row == first.row }) {
            let numbers = sorted.map(seatNumber).sorted()
            let consecutive = zip(numbers, numbers.dropFirst()).allSatisfy { $1 == $0 + 1 }
            let seatPart: String
            if numbers.count == 1 {
                seatPart = "Platz \(numbers[0])"
            } else if consecutive {
                seatPart = "Plätze \(numbers.first!)–\(numbers.last!)"
            } else {
                seatPart = "Plätze " + numbers.map(String.init).joined(separator: ", ")
            }
            return "Reihe \(rowLabel(first.row)) · \(seatPart)"
        }
        return sorted.map(shortLabel).joined(separator: ", ")
    }
}
