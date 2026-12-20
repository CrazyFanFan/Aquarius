//
//  Pod.swift
//  Aquarius
//
//  Created by Crazy凡 on 2019/11/29.
//  Copyright © 2019 Crazy凡. All rights reserved.
//

import Foundation

extension Pod {
    struct VersionInfo: Hashable, Codable {
        var version: String

        init(version: String) {
            self.version = version
        }
    }
}

final class Pod {
    let name: String
    let nameData: Data
    let lowercasedName: String
    let versionInfo: VersionInfo?
    let dependencies: [String]
    let dependents: [String]

    init(name: String, versionInfo: VersionInfo?, dependencies: [String] = [], dependents: [String] = []) {
        self.name = name
        nameData = .init(name.utf8)
        lowercasedName = name.lowercased()
        self.versionInfo = versionInfo
        self.dependencies = dependencies
        self.dependents = dependents
    }

    convenience init(podValue: String) {
        let (name, versionInfo) = Self.format(podValue: podValue)
        self.init(name: name, versionInfo: versionInfo)
    }

    convenience init?(map: [String: [String]]) {
        if let podValue = map.keys.first {
            let (name, versionInfo) = Self.format(podValue: podValue)
            let dependencies = map[podValue, default: []].map { Self.format(podValue: $0).name }
            self.init(name: name, versionInfo: versionInfo, dependencies: dependencies)
        } else {
            return nil
        }
    }

}

extension Pod: Hashable {
    func hash(into hasher: inout Hasher) {
        hasher.combine(versionInfo)
        hasher.combine(name)
        hasher.combine(dependencies)
        hasher.combine(dependents)
    }

    static func == (lhs: Pod, rhs: Pod) -> Bool {
        if lhs.versionInfo == rhs.versionInfo,
        lhs.name == rhs.name,
        lhs.dependencies == rhs.dependencies,
        lhs.dependents == rhs.dependents {
            return true
        }
        return false
    }
}

private extension Pod {
    static func format(podValue: String) -> (name: String, version: VersionInfo?) {
        if let index = podValue.firstIndex(of: " ") {
            let name = String(podValue[..<index])
            let versionInfo = VersionInfo(version: String(podValue[index...]).trimmingCharacters(in: .whitespaces))
            return (name, versionInfo)
        } else {
            return (podValue, nil)
        }
    }
}

extension Pod {
    func relatedModuleNames(_ isShowingDependents: Bool) -> [String] {
        isShowingDependents ? dependents : dependencies
    }
}

extension Pod: @unchecked Sendable {}
