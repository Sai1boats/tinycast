import Foundation

enum FinderDocument: String, Sendable, CaseIterable {
    case txt, md, docx, xlsx, json

    var contents: Data {
        switch self {
        case .txt, .md: Data()
        case .json: Data("{}\n".utf8)
        case .docx: Self.office(word: true)
        case .xlsx: Self.office(word: false)
        }
    }

    private static let relationships = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    private static let package = "http://schemas.openxmlformats.org/package/2006"
    private static let mime = "application/vnd.openxmlformats-officedocument"

    private static func office(word: Bool) -> Data {
        let main = word ? "word/document.xml" : "xl/workbook.xml"
        let type = word ? "wordprocessingml.document" : "spreadsheetml.sheet"
        let sheet = "worksheets/sheet1.xml"
        let override = word ? "" : """
            <Override PartName="/xl/\(sheet)" ContentType="\(mime).spreadsheetml.worksheet+xml"/>
            """
        var archive = FinderDocumentArchive()
        archive.add("[Content_Types].xml", """
            <Types xmlns="\(package)/content-types">
              <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
              <Default Extension="xml" ContentType="application/xml"/>
              <Override PartName="/\(main)" ContentType="\(mime).\(type).main+xml"/>
              \(override)
            </Types>
            """)
        archive.add("_rels/.rels", relationship("officeDocument", target: main))
        if word {
            archive.add(main, """
                <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
                  <w:body><w:p/></w:body>
                </w:document>
                """)
        } else {
            let namespace = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
            archive.add(main, """
                <workbook xmlns="\(namespace)" xmlns:r="\(relationships)">
                  <sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets>
                </workbook>
                """)
            archive.add("xl/_rels/workbook.xml.rels", relationship("worksheet", target: sheet))
            archive.add("xl/\(sheet)", #"<worksheet xmlns="\#(namespace)"><sheetData/></worksheet>"#)
        }
        return archive.contents
    }

    private static func relationship(_ kind: String, target: String) -> String {
        """
        <Relationships xmlns="\(package)/relationships">
          <Relationship Id="rId1" Type="\(relationships)/\(kind)" Target="\(target)"/>
        </Relationships>
        """
    }
}
