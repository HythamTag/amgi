//
//  CalendarDays.swift
//  AppCore
//

public import Foundation

extension Calendar {
    /// Days as people count them: tomorrow is 1, however late it is today.
    public func days(from start: Date, to end: Date) -> Int {
        dateComponents([.day], from: startOfDay(for: start), to: startOfDay(for: end)).day ?? 0
    }
}
