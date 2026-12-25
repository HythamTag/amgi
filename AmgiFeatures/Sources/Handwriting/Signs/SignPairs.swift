//
//  SignPairs.swift
//  Handwriting
//

import Foundation

/// Lays two versions of a formula beside each other: which signs are the same,
/// and which stand for another one.
struct SignPairs {
    /// Places in the old version that did not change.
    private(set) var same: [Int] = []
    private(set) var replaced: [(old: Int, new: Int)] = []
    let changeCount: Int

    init(from old: [String], to new: [String]) {
        let change = new.difference(from: old)
        changeCount = change.count
        var removed: Set<Int> = [], inserted: Set<Int> = []
        for one in change {
            switch one {
            case .remove(let place, _, _): removed.insert(place)
            case .insert(let place, _, _): inserted.insert(place)
            }
        }
        var before = 0, after = 0
        while before < old.count || after < new.count {
            // Behind the end of one of them there is nothing to compare with.
            let isGone = before < old.count && removed.contains(before), isNew = after < new.count && inserted.contains(after)
            switch (isGone, isNew) {
            case (true, true): replaced.append((before, after))
            case (false, false): same.append(before)
            default: break
            }
            if isGone || !isNew { before += 1 }
            if isNew || !isGone { after += 1 }
        }
    }
}
