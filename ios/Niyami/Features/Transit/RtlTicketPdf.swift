//
//  RtlTicketPdf.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import CommonCrypto
import CoreImage
import PDFKit
import UIKit

/// RTL's own PDF of a ticket: where it is, and what it says.
enum RtlTicketPdf {
    // RTL's site sends these to every visitor. They only shape the address, and protect nothing.
    private static let key = "87AYUB$%87R23+oppKOrhu%A"
    private static let start = "mtccscsoft@11042"
    private static let base = "https://bo.rtl.mv:4455/maldives/api/booking/v1/export"

    /// Where RTL's site gets the PDF of a booking, for a guest too.
    static func address(_ service: RtlService, booking: String) -> URL? {
        let kind: String
        switch service {
        case .bus:          kind = "busbookingticket"
        case .harbourFerry: kind = "vesselbookingticket"
        case .atollFerry:   kind = "ferriesticket"
        }
        let input = Data(booking.utf8), key = Data(key.utf8), iv = Data(start.utf8)
        var output = Data(count: input.count + kCCBlockSizeAES128)
        var written = 0
        let room = output.count
        let status = output.withUnsafeMutableBytes { out in
            input.withUnsafeBytes { text in key.withUnsafeBytes { k in iv.withUnsafeBytes { v in
                CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
                        k.baseAddress, key.count, v.baseAddress, text.baseAddress, input.count,
                        out.baseAddress, room, &written)
            } } }
        }
        guard status == kCCSuccess else { return nil }
        let hidden = Data(output.prefix(written).base64EncodedString().utf8).base64EncodedString()
        return URL(string: "\(base)/\(kind)/\(hidden)")
    }

    /// Nil when RTL has no ticket for it, or not yet.
    static func download(_ service: RtlService, booking: String) async throws -> Data? {
        guard let url = address(service, booking: booking) else { return nil }
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, _) = try await session.data(for: URLRequest(url: url, timeoutInterval: 20))
        return data.starts(with: Data("%PDF".utf8)) ? data : nil
    }

    // MARK: - Reading

    /// The codes on the ticket. What can't be found beside one is left out, never guessed.
    static func passes(in pdf: Data) -> [RtlPass] {
        guard let document = PDFDocument(data: pdf) else { return [] }
        return (0..<min(document.pageCount, 20)).compactMap(document.page).flatMap(passes)
    }

    private static func passes(on page: PDFPage) -> [RtlPass] {
        let codes = codes(on: page)
        guard !codes.isEmpty else { return [] }
        let rows = rows(of: page)
        let numbers = rows.flatMap { matches(#"(?<![\w-])\d{10,14}(?![\w-])"#, $0) }
        func beside(_ label: String) -> String? {
            rows.first { $0.lowercased().hasPrefix(label.lowercased()) }
                .map { $0.dropFirst(label.count).trimmingCharacters(in: CharacterSet(charactersIn: ": ")) }
                .flatMap { $0.isEmpty ? nil : $0 }
        }
        let times = validity(rows)
        return codes.enumerated().map { index, code in
            RtlPass(
                // With more codes than numbers, it isn't known which belongs to which.
                number: numbers.count == codes.count ? numbers[index] : nil,
                code: code, type: beside("Ticket Type"), trips: beside("Trip Count"),
                from: times?.0, until: times?.1,
                routes: beside("Valid On")?.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } ?? []
            )
        }
    }

    /// The page's text from top to bottom, with what is side by side on one row.
    private static func rows(of page: PDFPage) -> [String] {
        let lines = (page.selection(for: page.bounds(for: .mediaBox))?.selectionsByLine() ?? []).compactMap { line -> (box: CGRect, text: String)? in
            let text = (line.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : (line.bounds(for: page), text)
        }.sorted { $0.box.midY > $1.box.midY }
        var rows: [[(box: CGRect, text: String)]] = []
        for line in lines {
            if let last = rows.last?.first, abs(last.box.midY - line.box.midY) < 4 { rows[rows.count - 1].append(line) } else { rows.append([line]) }
        }
        return rows.map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ") }
    }

    /// Two dates on one row, and their times beside or below them.
    private static func validity(_ rows: [String]) -> (Date, Date)? {
        let day = #"[A-Z][a-z]{2} \d{2} \d{4}"#, time = #"\d{2}:\d{2}:\d{2}"#
        guard let i = rows.firstIndex(where: { matches(day, $0).count == 2 }) else { return nil }
        let days = matches(day, rows[i])
        guard let times = rows[i...].prefix(2).map({ matches(time, $0) }).first(where: { $0.count == 2 }) else { return nil }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "Indian/Maldives")
        format.dateFormat = "MMM dd yyyy HH:mm:ss"
        guard let from = format.date(from: "\(days[0]) \(times[0])"), let until = format.date(from: "\(days[1]) \(times[1])"),
              from <= until else { return nil }
        return (from, until)
    }

    private static func matches(_ pattern: String, _ text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }

    /// The QR codes, cut out of the page as they're printed, from top to bottom.
    private static func codes(on page: PDFPage) -> [Data] {
        let size = page.bounds(for: .mediaBox).size
        guard size.width > 0, size.height > 0 else { return [] }
        let scale = min(2400 / size.width, 3400 / size.height)
        let picture = page.thumbnail(of: CGSize(width: size.width * scale, height: size.height * scale), for: .mediaBox)
        guard let image = picture.cgImage,
              let finder = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]) else { return [] }
        let whole = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        return finder.features(in: CIImage(cgImage: image))
            .sorted { ($0.bounds.midY, -$0.bounds.midX) > ($1.bounds.midY, -$1.bounds.midX) }
            .compactMap { found in
                // Core Image counts from the bottom, the picture from the top.
                let box = found.bounds.insetBy(dx: -6, dy: -6)
                let cut = CGRect(x: box.minX, y: whole.height - box.maxY, width: box.width, height: box.height).integral.intersection(whole)
                return image.cropping(to: cut).flatMap { UIImage(cgImage: $0).pngData() }
            }
    }
}
