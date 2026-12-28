//
//  InterfaceCounters.swift
//  Net
//
//  Created by Serhiy Mytrovtsiy on 24/05/2020.
//  Using Swift 5.0.
//  Running on macOS 10.15.
//
//  Copyright © 2020 Serhiy Mytrovtsiy. All rights reserved.
//

import Darwin

func interfaceCounters(_ interfaceID: String) -> (upload: Int64, download: Int64)? {
    let index = if_nametoindex(interfaceID)
    guard index != 0 else { return nil }
    
    var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, Int32(index)]
    var size: size_t = 0
    guard sysctl(&mib, u_int(mib.count), nil, &size, nil, 0) == 0, size > 0 else { return nil }
    var buffer = [UInt8](repeating: 0, count: size)
    guard sysctl(&mib, u_int(mib.count), &buffer, &size, nil, 0) == 0 else { return nil }
    
    var offset = 0
    while offset + MemoryLayout<if_msghdr>.size <= size {
        var header = if_msghdr()
        buffer.withUnsafeBytes { src in
            _ = memcpy(&header, src.baseAddress?.advanced(by: offset), MemoryLayout<if_msghdr>.size)
        }
        guard header.ifm_msglen > 0 else { return nil }
        
        if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= size {
            var header2 = if_msghdr2()
            buffer.withUnsafeBytes { src in
                _ = memcpy(&header2, src.baseAddress?.advanced(by: offset), MemoryLayout<if_msghdr2>.size)
            }
            if UInt32(header2.ifm_index) == index {
                return (
                    upload: Int64(clamping: header2.ifm_data.ifi_obytes),
                    download: Int64(clamping: header2.ifm_data.ifi_ibytes)
                )
            }
        }
        
        offset += Int(header.ifm_msglen)
    }
    
    return nil
}
