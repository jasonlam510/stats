//
//  StorageDrivers.swift
//  Disk
//
//  Created by Serhiy Mytrovtsiy on 07/05/2020.
//  Using Swift 5.0.
//  Running on macOS 10.15.
//
//  Copyright © 2020 Serhiy Mytrovtsiy. All rights reserved.
//

import IOKit.storage

// Returns retained storage drivers keyed by registry entry ID.
func getDeviceIODrivers(_ media: io_registry_entry_t) -> [UInt64: io_registry_entry_t]? {
    IOObjectRetain(media)
    
    var entries = [media]
    defer { entries.forEach { IOObjectRelease($0) } }
    var visited: Set<UInt64> = []
    var drivers: [UInt64: io_registry_entry_t] = [:]
    var index = 0
    
    while index < entries.count {
        let entry = entries[index]
        index += 1
        var id: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(entry, &id) == KERN_SUCCESS else { return nil }
        guard visited.insert(id).inserted else { continue }
        guard visited.count <= 256 else { return nil }
        
        if IOObjectConformsTo(entry, kIOBlockStorageDriverClass) != 0 {
            drivers[id] = entry
            continue
        }
        
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetParentIterator(entry, kIOServicePlane, &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var parent = IOIteratorNext(iterator)
        while parent != 0 {
            entries.append(parent)
            parent = IOIteratorNext(iterator)
        }
        guard IOIteratorIsValid(iterator) != 0 else { return nil }
    }
    
    drivers.values.forEach { IOObjectRetain($0) }
    return drivers
}
