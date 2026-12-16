//
//  Log.swift
//  BarBarMan
//

import Foundation
import os

/// Central place for the app's loggers. View with:
/// `log stream --predicate 'subsystem == "com.hiimobapps.BarBarMan"' --level debug`
nonisolated enum Log {
    static let subsystem = "com.hiimobapps.BarBarMan"

    static let app = Logger(subsystem: subsystem, category: "App")
    static let menuBar = Logger(subsystem: subsystem, category: "MenuBar")
    static let events = Logger(subsystem: subsystem, category: "Events")
    static let capture = Logger(subsystem: subsystem, category: "Capture")
    static let rules = Logger(subsystem: subsystem, category: "Rules")
}
