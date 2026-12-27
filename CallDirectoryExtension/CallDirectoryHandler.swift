import Foundation
import CallKit

struct BlockRule: Codable {
    var kind: String
    var action: String?        // "block" (default) or "identify"
    var value: String
    var totalLength: Int?
    var note: String?
    var isEnabled: Bool?
}

struct NumberRange: Codable, Equatable { var start: Int64; var end: Int64 }
struct LabeledRange: Codable, Equatable { var start: Int64; var end: Int64; var label: String }

final class CallDirectoryHandler: CXCallDirectoryProvider {
    private let suiteName = "group.com.qcaller.shared"

    override func beginRequest(with context: CXCallDirectoryExtensionContext) {
        context.delegate = self

        let d = UserDefaults(suiteName: suiteName)
        let (newBlockRanges, newIdentifyRanges) = Self.buildRanges(from: d)
        let blockedTotal = newBlockRanges.reduce(Int64(0)) { $0 + ($1.end - $1.start + 1) }
        let identifiedTotal = newIdentifyRanges.reduce(Int64(0)) { $0 + ($1.end - $1.start + 1) }

        syncBlocking(newBlockRanges, in: context, defaults: d)
        syncIdentification(newIdentifyRanges, in: context, defaults: d)

        if let encoded = try? JSONEncoder().encode(newBlockRanges) {
            d?.set(encoded, forKey: "syncedRanges")
        }
        if let encodedId = try? JSONEncoder().encode(newIdentifyRanges) {
            d?.set(encodedId, forKey: "syncedIdentifyRanges")
        }
        d?.set(Int(blockedTotal + identifiedTotal), forKey: "lastLoadedCount")
        d?.set(Int(blockedTotal), forKey: "lastBlockedCount")
        d?.set(Int(identifiedTotal), forKey: "lastIdentifiedCount")
        d?.set(Date().timeIntervalSince1970, forKey: "lastLoadedAt")
        context.completeRequest()
    }

    private func syncBlocking(_ newRanges: [NumberRange], in context: CXCallDirectoryExtensionContext, defaults: UserDefaults?) {
        if context.isIncremental,
           let oldData = defaults?.data(forKey: "syncedRanges"),
           let oldRanges = try? JSONDecoder().decode([NumberRange].self, from: oldData) {
            for r in Self.subtract(oldRanges, newRanges) {
                Self.forEachNumber(from: r.start, to: r.end) { context.removeBlockingEntry(withPhoneNumber: $0) }
            }
            for r in Self.subtract(newRanges, oldRanges) {
                Self.forEachNumber(from: r.start, to: r.end) { context.addBlockingEntry(withNextSequentialPhoneNumber: $0) }
            }
        } else {
            if context.isIncremental { context.removeAllBlockingEntries() }
            for r in newRanges {
                Self.forEachNumber(from: r.start, to: r.end) { context.addBlockingEntry(withNextSequentialPhoneNumber: $0) }
            }
        }
    }

    private func syncIdentification(_ newRanges: [LabeledRange], in context: CXCallDirectoryExtensionContext, defaults: UserDefaults?) {
        if context.isIncremental,
           let oldData = defaults?.data(forKey: "syncedIdentifyRanges"),
           let oldRanges = try? JSONDecoder().decode([LabeledRange].self, from: oldData) {
            let (toRemove, toAdd) = Self.diffLabeled(oldRanges, newRanges)
            for r in toRemove {
                Self.forEachNumber(from: r.start, to: r.end) { context.removeIdentificationEntry(withPhoneNumber: $0) }
            }
            for r in toAdd {
                Self.forEachNumber(from: r.start, to: r.end) { context.addIdentificationEntry(withNextSequentialPhoneNumber: $0, label: r.label) }
            }
        } else {
            if context.isIncremental { context.removeAllIdentificationEntries() }
            for r in newRanges {
                Self.forEachNumber(from: r.start, to: r.end) { context.addIdentificationEntry(withNextSequentialPhoneNumber: $0, label: r.label) }
            }
        }
    }

    @inline(__always)
    private static func forEachNumber(from start: Int64, to end: Int64, _ body: (Int64) -> Void) {
        var n = start
        while n <= end {
            body(n)
            if n == Int64.max { break }
            n += 1
        }
    }

    private static func buildRanges(from defaults: UserDefaults?) -> ([NumberRange], [LabeledRange]) {
        var blockRanges: [NumberRange] = []
        var idRanges: [LabeledRange] = []

        if let data = defaults?.data(forKey: "rules"),
           let rules = try? JSONDecoder().decode([BlockRule].self, from: data) {
            for r in rules where r.isEnabled != false {
                guard let base = Int64(r.value), base > 0 else { continue }
                let isIdentify = (r.action == "identify")
                let maxMissing = isIdentify ? 5 : 6

                let range: NumberRange?
                if r.kind == "number" {
                    range = NumberRange(start: base, end: base)
                } else if let total = r.totalLength, total > r.value.count, total - r.value.count <= maxMissing {
                    var mult: Int64 = 1
                    for _ in 0..<(total - r.value.count) { mult *= 10 }
                    let (start, overflow1) = base.multipliedReportingOverflow(by: mult)
                    let (end, overflow2) = start.addingReportingOverflow(mult - 1)
                    range = (!overflow1 && !overflow2 && start > 0) ? NumberRange(start: start, end: end) : nil
                } else {
                    range = nil
                }

                guard let validRange = range else { continue }
                if isIdentify {
                    let label = (r.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !label.isEmpty {
                        idRanges.append(LabeledRange(start: validRange.start, end: validRange.end, label: label))
                    }
                } else {
                    blockRanges.append(validRange)
                }
            }
        }

        blockRanges.sort { $0.start < $1.start }
        var mergedBlock: [NumberRange] = []
        for r in blockRanges {
            if let last = mergedBlock.last, r.start <= last.end + 1 {
                mergedBlock[mergedBlock.count - 1].end = max(last.end, r.end)
            } else {
                mergedBlock.append(r)
            }
        }

        idRanges.sort { $0.start < $1.start }
        var mergedId: [LabeledRange] = []
        for r in idRanges {
            if let last = mergedId.last {
                if r.start <= last.end {
                    if r.end > last.end {
                        mergedId.append(LabeledRange(start: last.end + 1, end: r.end, label: r.label))
                    }
                } else if r.start == last.end + 1 && r.label == last.label {
                    mergedId[mergedId.count - 1].end = r.end
                } else {
                    mergedId.append(r)
                }
            } else {
                mergedId.append(r)
            }
        }

        return (mergedBlock, mergedId)
    }

    static func subtract(_ a: [NumberRange], _ b: [NumberRange]) -> [NumberRange] {
        var result: [NumberRange] = []
        var j = 0
        for interval in a {
            var curStart = interval.start
            let curEnd = interval.end
            while j < b.count && b[j].end < curStart { j += 1 }
            var k = j
            var exhausted = false
            while k < b.count && b[k].start <= curEnd {
                if b[k].start > curStart {
                    result.append(NumberRange(start: curStart, end: b[k].start - 1))
                }
                if b[k].end >= curEnd {
                    exhausted = true
                    break
                }
                curStart = b[k].end + 1
                k += 1
            }
            if !exhausted && curStart <= curEnd {
                result.append(NumberRange(start: curStart, end: curEnd))
            }
        }
        return result
    }

    static func diffLabeled(_ old: [LabeledRange], _ new: [LabeledRange]) -> ([NumberRange], [LabeledRange]) {
        var unchanged: [NumberRange] = []
        var i = 0, j = 0
        while i < old.count && j < new.count {
            let a = old[i], b = new[j]
            let s = max(a.start, b.start), e = min(a.end, b.end)
            if s <= e && a.label == b.label {
                unchanged.append(NumberRange(start: s, end: e))
            }
            if a.end < b.end { i += 1 } else { j += 1 }
        }

        let toRemove = subtract(old.map { NumberRange(start: $0.start, end: $0.end) }, unchanged)
        var toAdd: [LabeledRange] = []
        var u = 0
        for item in new {
            var curStart = item.start
            let curEnd = item.end
            while u < unchanged.count && unchanged[u].end < curStart { u += 1 }
            var k = u
            var exhausted = false
            while k < unchanged.count && unchanged[k].start <= curEnd {
                if unchanged[k].start > curStart {
                    toAdd.append(LabeledRange(start: curStart, end: unchanged[k].start - 1, label: item.label))
                }
                if unchanged[k].end >= curEnd {
                    exhausted = true
                    break
                }
                curStart = unchanged[k].end + 1
                k += 1
            }
            if !exhausted && curStart <= curEnd {
                toAdd.append(LabeledRange(start: curStart, end: curEnd, label: item.label))
            }
        }
        return (toRemove, toAdd)
    }
}

extension CallDirectoryHandler: CXCallDirectoryExtensionContextDelegate {
    func requestFailed(for extensionContext: CXCallDirectoryExtensionContext, withError error: Error) {
        let d = UserDefaults(suiteName: suiteName)
        d?.removeObject(forKey: "syncedRanges")
        d?.removeObject(forKey: "syncedIdentifyRanges")
    }
}
