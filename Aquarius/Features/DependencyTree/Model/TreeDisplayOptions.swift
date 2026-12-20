//
//  TreeDisplayOptions.swift
//  Aquarius
//
//  Created by Crazy凡 on 2020/1/6.
//  Copyright © 2020 Crazy凡. All rights reserved.
//

import SwiftUI

enum DependencyDirection: String, CaseIterable, Identifiable {
    var id: String { rawValue }

    case dependencies = "successors"
    case dependents = "predecessors"

    var title: LocalizedStringKey { self == .dependencies ? "Dependencies" : "Dependents" }
}

enum TreeSortOrder: String, CaseIterable {
    case alphabeticalAscending = "A → Z"
    case alphabeticalDescending = "Z → A"
    case countAscending = "0 → 9"
    case countDescending = "9 → 0"

    var systemImage: String {
        switch self {
        case .alphabeticalAscending, .countAscending:
            "arrow.up"
        case .alphabeticalDescending, .countDescending:
            "arrow.down"
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .alphabeticalAscending: "Name Ascending"
        case .alphabeticalDescending: "Name Descending"
        case .countAscending: "Count Ascending"
        case .countDescending: "Count Descending"
        }
    }
}
