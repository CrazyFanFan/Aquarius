//
//  Constants.swift
//  Aquarius
//
//  Created by Crazy凡 on 2020/1/6.
//  Copyright © 2020 Crazy凡. All rights reserved.
//

import SwiftUI

enum DetailMode: String, CaseIterable, Identifiable {
    var id: String { rawValue }

    case successors
    case predecessors

    var title: LocalizedStringKey { self == .successors ? "Dependencies" : "Dependents" }
}

enum OrderBy: String, CaseIterable {
    case alphabeticalAscending = "A → Z"
    case alphabeticalDescending = "Z → A"
    case numberAscending = "0 → 9"
    case numberDescending = "9 → 0"

    var systemImage: String {
        switch self {
        case .alphabeticalAscending, .numberAscending:
            "arrow.up"
        case .alphabeticalDescending, .numberDescending:
            "arrow.down"
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .alphabeticalAscending: "Name Ascending"
        case .alphabeticalDescending: "Name Descending"
        case .numberAscending: "Count Ascending"
        case .numberDescending: "Count Descending"
        }
    }
}
