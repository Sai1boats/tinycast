import Foundation

// These small, fixed OOXML parts fit in a stored ZIP without a compressor or temporary files.
struct FinderDocumentArchive {
    private var files = Data()
    private var directory = Data()
    private var count: UInt16 = 0

    mutating func add(_ path: String, _ text: String) {
        let offset = UInt32(files.count)
        let name = Data(path.utf8)
        let body = Data(text.utf8)
        var header = Data()
        header.appendWord(20)
        header.appendWord(0)
        header.appendWord(0)
        header.appendWord(0)
        header.appendWord(0x21) // 1980-01-01, the earliest DOS date.
        header.appendDoubleWord(Zlib.crc32(body))
        header.appendDoubleWord(UInt32(body.count))
        header.appendDoubleWord(UInt32(body.count))
        header.appendWord(UInt16(name.count))
        header.appendWord(0)

        files.appendDoubleWord(0x04034B50)
        files.append(header)
        files.append(name)
        files.append(body)

        directory.appendDoubleWord(0x02014B50)
        directory.appendWord(20)
        directory.append(header)
        directory.append(Data(count: 10))
        directory.appendDoubleWord(offset)
        directory.append(name)
        count += 1
    }

    var contents: Data {
        var result = files + directory
        result.appendDoubleWord(0x06054B50)
        result.appendDoubleWord(0)
        result.appendWord(count)
        result.appendWord(count)
        result.appendDoubleWord(UInt32(directory.count))
        result.appendDoubleWord(UInt32(files.count))
        result.appendWord(0)
        return result
    }
}

private extension Data {
    mutating func appendWord(_ value: UInt16) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }

    mutating func appendDoubleWord(_ value: UInt32) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
