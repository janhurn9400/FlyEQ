import Foundation

/// One wish applied to an EQ with "Describe a change".
public struct EQChange: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    /// What the user wrote.
    public var text: String
    /// The wish was German: its summary is shown in the same language.
    public var german: Bool
    public var edits: [EQTuner.Edit]
    /// 1 = as suggested, lower gentler, higher stronger.
    public var strength: Double
    public var isOn: Bool

    public static let strengthRange = 0.4...1.7

    public init(id: UUID = UUID(), date: Date = .now, text: String, german: Bool = false, edits: [EQTuner.Edit],
                strength: Double = 1, isOn: Bool = true) {
        self.id = id
        self.date = date
        self.text = text
        self.german = german
        self.edits = edits
        self.strength = strength
        self.isOn = isOn
    }

    /// What it adds to the curve now (nothing while it is off).
    var bands: [PEQBand] {
        guard isOn else { return [] }
        return edits.map { e in
            PEQBand(frequency: e.target.centerHz, gain: min(12, max(-12, e.gainDB * strength)), q: e.qValue).clamped
        }
    }
}

/// The described changes of one EQ, oldest first. Each can be turned off, made gentler or stronger, reworded or removed
/// later, on its own. While the curve is only made of them it is built again from the curve before the first one, so
/// turning everything off gives that back exactly. Once the user changed the curve by hand, only the difference a
/// change makes is taken out or put in, and the user's own work stays.
public struct EQChangeLog: Codable, Hashable, Sendable {
    public private(set) var changes: [EQChange] = []
    /// The curve before the first change.
    public private(set) var origin: [PEQBand]
    /// The curve the changes gave last.
    private var result: [PEQBand]
    /// The curve was changed by hand since.
    private var editedByHand = false

    static let maxChanges = 20

    public init(origin: [PEQBand]) {
        self.origin = origin
        result = origin
    }

    public var hasActive: Bool { changes.contains { $0.isOn } }
    public func isEditedByHand(_ bands: [PEQBand]) -> Bool { editedByHand || bands != result }

    /// Changes the list and returns the curve that goes with it; `bands` is the curve now.
    public mutating func update(_ bands: [PEQBand], _ change: (inout [EQChange]) -> Void) -> [PEQBand] {
        let before = changes.flatMap(\.bands)
        change(&changes)
        while changes.count > Self.maxChanges {
            origin = Self.applying(changes[0].bands, to: origin)
            changes.removeFirst()
        }
        if isEditedByHand(bands) {
            editedByHand = true
            result = Self.shifting(bands, from: before, to: changes.flatMap(\.bands))
        } else {
            result = changes.reduce(origin) { Self.applying($1.bands, to: $0) }
        }
        return result
    }

    private static func isFlat(_ bands: [PEQBand]) -> Bool { bands.allSatisfy { $0.gain == 0 } }

    private static func applying(_ added: [PEQBand], to bands: [PEQBand]) -> [PEQBand] {
        guard !added.isEmpty else { return bands }
        return PEQFit.adding(added, to: isFlat(bands) ? [] : bands).map(\.clamped)
    }

    private static func shifting(_ bands: [PEQBand], from old: [PEQBand], to new: [PEQBand]) -> [PEQBand] {
        var gone = old, come: [PEQBand] = []
        for b in new {
            if let i = gone.firstIndex(of: b) { gone.remove(at: i) } else { come.append(b) }
        }
        var out = bands, add: [PEQBand] = []
        // A band that is still there is taken out; one the user moved is balanced by its opposite.
        for b in gone {
            if let i = out.firstIndex(of: b) { out.remove(at: i) } else { add.append(b.opposite) }
        }
        for b in come {
            if let i = out.firstIndex(of: b.opposite) { out.remove(at: i) } else { add.append(b) }
        }
        return add.isEmpty ? out : PEQFit.adding(add, to: out).map(\.clamped)
    }
}

private extension PEQBand {
    /// Takes away what the band gives: peaking bands with the same gain up and down cancel out.
    var opposite: PEQBand {
        var b = self
        b.gain = -gain
        return b
    }
}
