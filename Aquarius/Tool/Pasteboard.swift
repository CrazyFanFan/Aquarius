//
//  Pasteboard.swift
//  Aquarius
//
//  Created by Crazy凡 on 2019/11/30.
//  Copyright © 2019 Crazy凡. All rights reserved.
//

import AppKit
import Foundation

@MainActor enum Pasteboard {
    private static let pasteboard = NSPasteboard.general

    @discardableResult static func write(_ string: String) -> Bool {
        return autoreleasepool {
            pasteboard.declareTypes([.string], owner: nil)
            return pasteboard.setString(string, forType: .string)
        }
    }

    static func write(_ data: Data, to pasteboard: NSPasteboard) -> Bool {
        autoreleasepool {
            pasteboard.declareTypes([.string], owner: nil)
            return pasteboard.setData(data, forType: .string)
        }
    }
}
