import CoreGraphics
import Foundation

/// Ergebnis der Saalplan-Erkennung: Raster und Zellen, in denen ein Sitz erkannt wurde.
nonisolated struct DetectedSeatPlan {
    var rows: Int
    var columns: Int
    var seats: Set<SeatPosition>

    var layout: HallLayout {
        var hidden = Set<String>()
        for r in 0..<rows {
            for c in 0..<columns where !seats.contains(SeatPosition(row: r, column: c)) {
                hidden.insert(SeatPosition(row: r, column: c).key)
            }
        }
        return HallLayout(rows: rows, columns: columns, rowLetters: false, hidden: hidden)
    }
}

/// Erkennt Sitzplätze in einem Screenshot eines Saalplans (z. B. von einer Kino-Website).
///
/// Vorgehen ohne ML: Hintergrundfarbe bestimmen, Vordergrund in zusammenhängende Flächen
/// zerlegen, die häufigste ungefähr quadratische Flächengröße als Sitzgröße annehmen,
/// passende Flächen als Sitze werten und deren Mittelpunkte auf ein Raster abbilden.
nonisolated enum SeatPlanDetector {

    enum Failure: Error {
        case unreadableImage
        case noSeatsFound
        case tooLarge(rows: Int, columns: Int)
    }

    private struct Box {
        var minX: Int, minY: Int, maxX: Int, maxY: Int, count: Int
        var w: Int { maxX - minX + 1 }
        var h: Int { maxY - minY + 1 }
        var fill: Double { Double(count) / Double(w * h) }
    }

    private struct Center { var x: Double; var y: Double }

    static func detect(_ image: CGImage, maxRows: Int = 40, maxColumns: Int = 50) -> Result<DetectedSeatPlan, Failure> {
        guard let bitmap = Bitmap(image) else { return .failure(.unreadableImage) }
        let boxes = components(in: bitmap)
        guard let (centers, seatW, seatH) = seatCenters(from: boxes, width: bitmap.width, height: bitmap.height),
              centers.count >= 4 else { return .failure(.noSeatsFound) }
        return grid(from: centers, seatW: seatW, seatH: seatH, maxRows: maxRows, maxColumns: maxColumns)
    }

    // MARK: - Bitmap

    private struct Bitmap {
        let width: Int
        let height: Int
        var pixels: [UInt8]

        init?(_ image: CGImage) {
            // Auf max. ~1,5 Megapixel verkleinern – reicht für Sitzlücken und ist schnell genug.
            let scale = min(1.0, (1_500_000.0 / Double(image.width * image.height)).squareRoot())
            width = max(1, Int(Double(image.width) * scale))
            height = max(1, Int(Double(image.height) * scale))
            pixels = [UInt8](repeating: 0, count: width * height * 4)
            let (w, h) = (width, height)
            let ok = pixels.withUnsafeMutableBytes { buffer -> Bool in
                guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h,
                                          bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
                ctx.interpolationQuality = .medium
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            if !ok { return nil }
        }
    }

    // MARK: - Vordergrund und Zusammenhangskomponenten

    private static func components(in bitmap: Bitmap) -> [Box] {
        let w = bitmap.width, h = bitmap.height
        return bitmap.pixels.withUnsafeBufferPointer { px -> [Box] in
            // Hintergrund = häufigste Farbe (4 Bit pro Kanal quantisiert).
            var bins = [Int](repeating: 0, count: 4096)
            var sums = [(Int, Int, Int)](repeating: (0, 0, 0), count: 4096)
            var i = 0
            while i < w * h {
                let o = i * 4
                let r = Int(px[o]), g = Int(px[o + 1]), b = Int(px[o + 2])
                let bin = (r >> 4) << 8 | (g >> 4) << 4 | (b >> 4)
                bins[bin] += 1
                sums[bin].0 += r; sums[bin].1 += g; sums[bin].2 += b
                i += 3
            }
            let top = bins.indices.max { bins[$0] < bins[$1] } ?? 0
            let n = max(1, bins[top])
            let bgR = sums[top].0 / n, bgG = sums[top].1 / n, bgB = sums[top].2 / n

            var foreground = [Bool](repeating: false, count: w * h)
            for p in 0..<(w * h) {
                let o = p * 4
                let d = abs(Int(px[o]) - bgR) + abs(Int(px[o + 1]) - bgG) + abs(Int(px[o + 2]) - bgB)
                foreground[p] = d > 60
            }

            var visited = [Bool](repeating: false, count: w * h)
            var stack = [Int]()
            var boxes = [Box]()
            for start in 0..<(w * h) where foreground[start] && !visited[start] {
                visited[start] = true
                stack.append(start)
                var box = Box(minX: start % w, minY: start / w, maxX: start % w, maxY: start / w, count: 0)
                while let p = stack.popLast() {
                    let x = p % w, y = p / w
                    box.count += 1
                    if x < box.minX { box.minX = x }
                    if x > box.maxX { box.maxX = x }
                    if y < box.minY { box.minY = y }
                    if y > box.maxY { box.maxY = y }
                    if x > 0, foreground[p - 1], !visited[p - 1] { visited[p - 1] = true; stack.append(p - 1) }
                    if x < w - 1, foreground[p + 1], !visited[p + 1] { visited[p + 1] = true; stack.append(p + 1) }
                    if y > 0, foreground[p - w], !visited[p - w] { visited[p - w] = true; stack.append(p - w) }
                    if y < h - 1, foreground[p + w], !visited[p + w] { visited[p + w] = true; stack.append(p + w) }
                }
                boxes.append(box)
            }
            return boxes
        }
    }

    // MARK: - Sitze auswählen

    private static func seatCenters(from boxes: [Box], width: Int, height: Int) -> ([Center], Double, Double)? {
        let candidates = boxes.filter {
            $0.w >= 5 && $0.h >= 5 && $0.w <= width / 4 && $0.h <= height / 4 && $0.fill >= 0.4
        }
        let squarish = candidates.filter {
            let a = Double($0.w) / Double($0.h)
            return a >= 0.75 && a <= 1.33
        }
        guard !squarish.isEmpty else { return nil }

        // Häufigste Größe: Box mit den meisten gleich großen Nachbarn (±15 %).
        let sample = squarish.count > 2500 ? Array(squarish.prefix(2500)) : squarish
        func similar(_ a: Box, _ b: Box, _ tol: Double) -> Bool {
            abs(Double(a.w - b.w)) <= tol * Double(a.w) && abs(Double(a.h - b.h)) <= tol * Double(a.h)
        }
        var best = sample[0], bestCount = 0
        for s in sample {
            let c = sample.reduce(0) { similar(s, $1, 0.15) ? $0 + 1 : $0 }
            if c > bestCount { best = s; bestCount = c }
        }
        let peers = sample.filter { similar(best, $0, 0.15) }
        let seatW = median(peers.map { Double($0.w) })
        let seatH = median(peers.map { Double($0.h) })

        var centers = [Center]()
        for b in candidates {
            let wr = Double(b.w) / seatW, hr = Double(b.h) / seatH
            guard hr >= 0.7 && hr <= 1.3 else { continue }
            let cy = Double(b.minY + b.maxY) / 2
            if wr >= 0.7 && wr <= 1.3 {
                centers.append(Center(x: Double(b.minX + b.maxX) / 2, y: cy))
            } else if wr > 1.6 && b.fill >= 0.6 {
                // Aneinanderstoßende Sitze ohne Lücke aufteilen.
                let k = max(2, Int(wr.rounded()))
                let step = Double(b.w) / Double(k)
                for j in 0..<k {
                    centers.append(Center(x: Double(b.minX) + step * (Double(j) + 0.5), y: cy))
                }
            }
        }

        // Nur dichte Gruppen behalten (entfernt einzelne Buchstaben, Icons, Buttons).
        let n = centers.count
        guard n > 0 else { return nil }
        var parent = Array(0..<n)
        func find(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        for i in 0..<n {
            for j in (i + 1)..<n
            where abs(centers[i].x - centers[j].x) <= 4 * seatW && abs(centers[i].y - centers[j].y) <= 4 * seatH {
                parent[find(i)] = find(j)
            }
        }
        var groups = [Int: [Int]]()
        for i in 0..<n { groups[find(i), default: []].append(i) }
        let largest = groups.values.map(\.count).max() ?? 0
        let minSize = max(4, Int(Double(largest) * 0.2))
        let kept = groups.values.filter { $0.count >= minSize }.flatMap { $0 }.map { centers[$0] }
        return (kept, seatW, seatH)
    }

    // MARK: - Raster

    private static func grid(from centers: [Center], seatW: Double, seatH: Double,
                             maxRows: Int, maxColumns: Int) -> Result<DetectedSeatPlan, Failure> {
        // Abstand benachbarter Sitze (Median der kürzesten Abstände nach rechts bzw. unten).
        var dxs = [Double](), dys = [Double]()
        for a in centers {
            var bestX = Double.infinity, bestY = Double.infinity
            for b in centers {
                let dx = b.x - a.x, dy = b.y - a.y
                if abs(dy) < 0.5 * seatH && dx > 0.5 * seatW { bestX = min(bestX, dx) }
                if abs(dx) < 0.5 * seatW && dy > 0.5 * seatH { bestY = min(bestY, dy) }
            }
            if bestX.isFinite { dxs.append(bestX) }
            if bestY.isFinite { dys.append(bestY) }
        }
        let pitchX = dxs.isEmpty ? seatW * 1.15 : median(dxs)
        let pitchY = dys.isEmpty ? seatH * 1.15 : median(dys)

        let rowOf = indices(for: centers.map(\.y), tolerance: 0.5 * seatH, pitch: pitchY)
        let colOf = indices(for: centers.map(\.x), tolerance: 0.5 * seatW, pitch: pitchX)

        var seats = Set<SeatPosition>()
        for i in centers.indices {
            seats.insert(SeatPosition(row: rowOf[i], column: colOf[i]))
        }
        let rows = (seats.map(\.row).max() ?? 0) + 1
        let columns = (seats.map(\.column).max() ?? 0) + 1
        guard rows <= maxRows, columns <= maxColumns else {
            return .failure(.tooLarge(rows: rows, columns: columns))
        }
        return .success(DetectedSeatPlan(rows: rows, columns: columns, seats: seats))
    }

    /// Fasst Koordinaten zu Gruppen zusammen und nummeriert sie nach Abstand,
    /// sodass leere Reihen/Spalten (Gänge) als Lücke erhalten bleiben.
    private static func indices(for values: [Double], tolerance: Double, pitch: Double) -> [Int] {
        let order = values.indices.sorted { values[$0] < values[$1] }
        var groupMeans = [Double]()
        var groupOf = [Int](repeating: 0, count: values.count)
        var sum = 0.0, count = 0
        for i in order {
            let v = values[i]
            if count > 0 && v - sum / Double(count) > tolerance {
                groupMeans.append(sum / Double(count))
                sum = 0; count = 0
            }
            sum += v; count += 1
            groupOf[i] = groupMeans.count
        }
        groupMeans.append(sum / Double(count))
        // Index schrittweise aus dem Abstand zur jeweils vorigen Gruppe ableiten. Ein globales
        // Runden auf (Position − Anfang) / Abstand driftet bei ungleichmäßigen Sitzabständen,
        // sodass zwei Sitze in derselben Zelle landen und anderswo Lücken entstehen.
        var indexOfGroup = [0]
        for k in groupMeans.indices.dropFirst() {
            let steps = max(1, Int(((groupMeans[k] - groupMeans[k - 1]) / pitch).rounded()))
            indexOfGroup.append(indexOfGroup[k - 1] + steps)
        }
        return groupOf.map { indexOfGroup[$0] }
    }

    private static func median(_ values: [Double]) -> Double {
        let s = values.sorted()
        return s.isEmpty ? 0 : s[s.count / 2]
    }
}

extension HallLayout {
    /// Reihenfolge der Reihen umkehren (falls die Leinwand im Bild unten liegt).
    nonisolated func flippedVertically() -> HallLayout {
        var copy = self
        copy.hidden = Set(hidden.compactMap { key in
            let parts = key.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2 else { return nil }
            return SeatPosition(row: rows - 1 - parts[0], column: parts[1]).key
        })
        copy.special = Set(special.compactMap { tag in
            let pieces = tag.split(separator: "@")
            guard pieces.count == 2 else { return nil }
            let parts = pieces[1].split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2 else { return nil }
            return "\(pieces[0])@" + SeatPosition(row: rows - 1 - parts[0], column: parts[1]).key
        })
        return copy
    }
}
