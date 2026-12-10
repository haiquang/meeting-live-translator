import Foundation
import AppKit
import PDFKit

public enum MeetingMinutesExporter {
    // MARK: - Internal AST & Styling Models

    private enum InlineStyle: Sendable {
        case plain
        case bold
        case italic
        case boldItalic
        case code
    }

    private struct InlineRun: Sendable {
        let text: String
        let style: InlineStyle
    }

    private enum DocumentBlock: Sendable {
        case heading(level: Int, runs: [InlineRun])
        case paragraph(runs: [InlineRun])
        case bullet(level: Int, runs: [InlineRun])
        case quote(runs: [InlineRun])
        case table(headers: [String], rows: [[String]], columnRatios: [Double])
    }

    // MARK: - Public API

    public static func renderHTML(markdown: String, documentTitle: String = "Biên bản cuộc họp") -> String {
        let blocks = parseBlocks(markdown)
        let bodyHTML = blocksToHTML(blocks)
        let escapedTitle = escapeXML(documentTitle)
        let htmlLang = isVietnameseDocument(markdown: markdown, title: documentTitle) ? "vi" : "en"

        return """
        <!DOCTYPE html>
        <html lang="\(htmlLang)">
        <head>
        <meta charset="UTF-8">
        <title>\(escapedTitle)</title>
        <style>
          @page {
            size: A4;
            margin: 19mm;
          }
          body {
            font-family: -apple-system, BlinkMacSystemFont, "Helvetica Neue", Arial, sans-serif;
            font-size: 10pt;
            line-height: 1.5;
            color: #1F2937;
            margin: 0;
            padding: 0;
          }
          h1 {
            font-size: 15.5pt;
            font-weight: 700;
            color: #0F172A;
            margin: 0 0 8pt 0;
            padding-bottom: 5pt;
            border-bottom: 1.5pt solid #0F766E;
          }
          h2 {
            font-size: 11.5pt;
            font-weight: 700;
            color: #0F766E;
            margin: 12pt 0 4.5pt 0;
          }
          h3 {
            font-size: 10.2pt;
            font-weight: 600;
            color: #1E293B;
            margin: 8.5pt 0 3pt 0;
          }
          p {
            margin: 3pt 0 5.5pt 0;
          }
          ul {
            margin: 3pt 0 6pt 0;
            padding-left: 16pt;
          }
          ul.nested {
            margin: 2pt 0 3pt 0;
            padding-left: 14pt;
          }
          li {
            margin: 2.5pt 0;
          }
          blockquote {
            margin: 5pt 0 7pt 0;
            padding: 6.5pt 10pt;
            background-color: #F0FDF9;
            border-left: 3pt solid #0F766E;
            color: #0F172A;
          }
          blockquote p {
            margin: 0;
          }
          table {
            width: 100%;
            table-layout: fixed;
            border-collapse: collapse;
            margin: 6pt 0 10pt 0;
            font-size: 9pt;
          }
          th, td {
            border: 0.6pt solid #CBD5E1;
            padding: 5pt 6.5pt;
            text-align: left;
            vertical-align: top;
            word-wrap: break-word;
          }
          th {
            background-color: #EEF4F5;
            font-weight: 700;
            color: #0F172A;
          }
          tr:nth-child(even) td {
            background-color: #F8FAFC;
          }
          code {
            font-family: Menlo, Monaco, monospace;
            font-size: 8.8pt;
            background-color: #F1F5F9;
            padding: 1pt 3pt;
            border-radius: 2pt;
          }
        </style>
        </head>
        <body>
        \(bodyHTML)
        </body>
        </html>
        """
    }

    @MainActor
    public static func exportDOCX(markdown: String, documentTitle: String = "Biên bản cuộc họp") throws -> Data {
        let blocks = parseBlocks(markdown)
        let isVI = isVietnameseDocument(markdown: markdown, title: documentTitle)
        let cleanTitle = documentTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (isVI ? "Biên bản cuộc họp" : "Meeting Minutes")
            : documentTitle.trimmingCharacters(in: .whitespacesAndNewlines)

        let entries: [(String, Data)] = [
            ("[Content_Types].xml", Data(docxContentTypesXML.utf8)),
            ("_rels/.rels", Data(docxRootRelsXML.utf8)),
            ("word/_rels/document.xml.rels", Data(docxDocumentRelsXML.utf8)),
            ("word/styles.xml", Data(docxStylesXML.utf8)),
            ("word/footer1.xml", Data(buildDocxFooterXML(documentTitle: cleanTitle, isVietnamese: isVI).utf8)),
            ("word/document.xml", Data(buildDocxDocumentXML(blocks: blocks).utf8))
        ]

        return MiniZipWriter.buildArchive(entries: entries)
    }

    @MainActor
    public static func exportPDF(markdown: String, documentTitle: String = "Biên bản cuộc họp") throws -> Data {
        let blocks = parseBlocks(markdown)
        let isVI = isVietnameseDocument(markdown: markdown, title: documentTitle)
        let cleanTitle = documentTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (isVI ? "Biên bản cuộc họp" : "Meeting Minutes")
            : documentTitle.trimmingCharacters(in: .whitespacesAndNewlines)

        // ISO A4 in points (210mm x 297mm)
        let pageSize = NSSize(width: 595.28, height: 841.89)
        let margin: CGFloat = 54.0 // ~19 mm
        let footerReserve: CGFloat = 24.0
        let contentWidth = pageSize.width - (margin * 2.0)
        let maxBodyY = pageSize.height - margin - footerReserve

        // Pass 1: compute total page count using exact same pagination geometry
        let totalPages = try paginateAndDrawPDF(
            blocks: blocks,
            documentTitle: cleanTitle,
            isVietnamese: isVI,
            pageSize: pageSize,
            margin: margin,
            contentWidth: contentWidth,
            maxBodyY: maxBodyY,
            totalPages: 0,
            cgContext: nil
        )

        // Pass 2: render paginated PDF pages into CGContext
        let pdfData = NSMutableData()
        var mediaBox = CGRect(origin: .zero, size: pageSize)
        guard let consumer = CGDataConsumer(data: pdfData),
              let cgContext = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw NSError(
                domain: "MeetingMinutesExporter",
                code: -3,
                userInfo: [NSLocalizedDescriptionKey: "Không thể khởi tạo CGContext để tạo PDF."]
            )
        }

        _ = try paginateAndDrawPDF(
            blocks: blocks,
            documentTitle: cleanTitle,
            isVietnamese: isVI,
            pageSize: pageSize,
            margin: margin,
            contentWidth: contentWidth,
            maxBodyY: maxBodyY,
            totalPages: max(1, totalPages),
            cgContext: cgContext
        )

        cgContext.closePDF()
        let resultData = pdfData as Data
        guard isValidPDFData(resultData) else {
            throw NSError(
                domain: "MeetingMinutesExporter",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Không thể tạo file PDF từ nội dung biên bản."]
            )
        }
        return resultData
    }

    // MARK: - Paginated A4 PDF Engine

    private enum PDFPalette {
        static let headingDark = NSColor(srgbRed: 15/255, green: 23/255, blue: 42/255, alpha: 1)      // #0F172A
        static let tealAccent = NSColor(srgbRed: 15/255, green: 118/255, blue: 110/255, alpha: 1)     // #0F766E
        static let subheadingSlate = NSColor(srgbRed: 30/255, green: 41/255, blue: 59/255, alpha: 1)  // #1E293B
        static let bodyInk = NSColor(srgbRed: 31/255, green: 41/255, blue: 55/255, alpha: 1)          // #1F2937
        static let mutedInk = NSColor(srgbRed: 100/255, green: 116/255, blue: 139/255, alpha: 1)    // #64748B
        static let calloutFill = NSColor(srgbRed: 240/255, green: 253/255, blue: 249/255, alpha: 1) // #F0FDF9
        static let tableHeaderFill = NSColor(srgbRed: 238/255, green: 244/255, blue: 245/255, alpha: 1) // #EEF4F5
        static let tableAltFill = NSColor(srgbRed: 248/255, green: 250/255, blue: 252/255, alpha: 1) // #F8FAFC
        static let tableBorder = NSColor(srgbRed: 203/255, green: 213/255, blue: 225/255, alpha: 1) // #CBD5E1
        static let footerRule = NSColor(srgbRed: 226/255, green: 232/255, blue: 240/255, alpha: 1)  // #E2E8F0
        static let codeFill = NSColor(srgbRed: 241/255, green: 245/255, blue: 249/255, alpha: 1)    // #F1F5F9
    }

    @MainActor
    @discardableResult
    private static func paginateAndDrawPDF(
        blocks: [DocumentBlock],
        documentTitle: String,
        isVietnamese: Bool,
        pageSize: NSSize,
        margin: CGFloat,
        contentWidth: CGFloat,
        maxBodyY: CGFloat,
        totalPages: Int,
        cgContext: CGContext?
    ) throws -> Int {
        var pageNumber = 0
        var cursorY: CGFloat = margin
        var prevNSContext: NSGraphicsContext?

        func beginPage() {
            pageNumber += 1
            cursorY = margin
            guard let cgContext else { return }
            cgContext.beginPDFPage(nil)
            cgContext.saveGState()
            cgContext.setFillColor(NSColor.white.cgColor)
            cgContext.fill(CGRect(origin: .zero, size: pageSize))
            // Flip coordinates so y=0 is top of ISO A4 page
            cgContext.translateBy(x: 0, y: pageSize.height)
            cgContext.scaleBy(x: 1.0, y: -1.0)
            prevNSContext = NSGraphicsContext.current
            NSGraphicsContext.current = NSGraphicsContext(cgContext: cgContext, flipped: true)
        }

        func endPage() {
            guard let cgContext else { return }
            drawPDFFooter(
                pageNumber: pageNumber,
                totalPages: totalPages,
                documentTitle: documentTitle,
                isVietnamese: isVietnamese,
                pageSize: pageSize,
                margin: margin,
                contentWidth: contentWidth
            )
            NSGraphicsContext.current = prevNSContext
            prevNSContext = nil
            cgContext.restoreGState()
            cgContext.endPDFPage()
        }

        func advanceToNewPage() {
            endPage()
            beginPage()
        }

        func ensureSpace(_ neededHeight: CGFloat) {
            if cursorY > margin && (cursorY + neededHeight) > maxBodyY {
                advanceToNewPage()
            }
        }

        beginPage()

        for (index, block) in blocks.enumerated() {
            switch block {
            case let .heading(level, runs):
                let isFirst = (index == 0)
                let fontSize: CGFloat = level == 1 ? 15.5 : (level == 2 ? 11.5 : 10.2)
                let weight: NSFont.Weight = level <= 2 ? .bold : .semibold
                let color: NSColor = level == 1 ? PDFPalette.headingDark : (level == 2 ? PDFPalette.tealAccent : PDFPalette.subheadingSlate)
                let spaceBefore: CGFloat = isFirst ? 0 : (level == 1 ? 10 : (level == 2 ? 12 : 8.5))
                let spaceAfter: CGFloat = level == 1 ? 9 : (level == 2 ? 4.5 : 3.0)
                let underlineExtra: CGFloat = level == 1 ? 6.0 : 0

                let attr = buildAttributedString(
                    runs: runs,
                    baseSize: fontSize,
                    weight: weight,
                    color: color,
                    lineSpacing: 2.5
                )
                let measuredH = measureHeight(attr, maxWidth: contentWidth)
                let keepWithNextBuffer: CGFloat = level == 1 ? 58 : 48
                let effectiveBefore = (cursorY <= margin + 1) ? 0 : spaceBefore
                ensureSpace(effectiveBefore + measuredH + underlineExtra + spaceAfter + keepWithNextBuffer)

                if cursorY > margin + 1 {
                    cursorY += spaceBefore
                }
                if cgContext != nil {
                    drawAttributed(attr, in: CGRect(x: margin, y: cursorY, width: contentWidth, height: measuredH))
                }
                cursorY += measuredH

                if level == 1 {
                    cursorY += 3.5
                    if let cgContext {
                        cgContext.saveGState()
                        cgContext.setFillColor(PDFPalette.tealAccent.cgColor)
                        cgContext.fill(CGRect(x: margin, y: cursorY, width: contentWidth, height: 1.5))
                        cgContext.restoreGState()
                    }
                    cursorY += 2.5
                }
                cursorY += spaceAfter

            case let .paragraph(runs):
                let attr = buildAttributedString(
                    runs: runs,
                    baseSize: 9.6,
                    weight: .regular,
                    color: PDFPalette.bodyInk,
                    lineSpacing: 3.2
                )
                let measuredH = measureHeight(attr, maxWidth: contentWidth)
                ensureSpace(measuredH + 5.0)
                if cgContext != nil {
                    drawAttributed(attr, in: CGRect(x: margin, y: cursorY, width: contentWidth, height: measuredH))
                }
                cursorY += measuredH + 5.0

            case let .bullet(level, runs):
                let indent: CGFloat = level == 0 ? 14.0 : 26.0
                let bulletX = margin + (level == 0 ? 3.0 : 15.0)
                let textX = margin + indent
                let textW = max(120, contentWidth - indent)
                let bulletGlyph = level == 0 ? "•" : "◦"

                let attr = buildAttributedString(
                    runs: runs,
                    baseSize: 9.5,
                    weight: .regular,
                    color: PDFPalette.bodyInk,
                    lineSpacing: 2.8
                )
                let measuredH = measureHeight(attr, maxWidth: textW)
                ensureSpace(measuredH + 2.8)

                if cgContext != nil {
                    let bulletAttr = NSAttributedString(
                        string: bulletGlyph,
                        attributes: [
                            .font: NSFont.systemFont(ofSize: 9.5, weight: .semibold),
                            .foregroundColor: level == 0 ? PDFPalette.tealAccent : PDFPalette.mutedInk
                        ]
                    )
                    drawAttributed(bulletAttr, in: CGRect(x: bulletX, y: cursorY, width: 10, height: 14))
                    drawAttributed(attr, in: CGRect(x: textX, y: cursorY, width: textW, height: measuredH))
                }
                cursorY += measuredH + 2.8

            case let .quote(runs):
                let padH: CGFloat = 10.0
                let padV: CGFloat = 7.0
                let barW: CGFloat = 3.0
                let textX = margin + barW + padH
                let textW = max(120, contentWidth - barW - (padH * 2.0))

                let attr = buildAttributedString(
                    runs: runs,
                    baseSize: 9.5,
                    weight: .regular,
                    color: PDFPalette.headingDark,
                    lineSpacing: 3.0
                )
                let measuredH = measureHeight(attr, maxWidth: textW)
                let boxH = measuredH + (padV * 2.0)
                let spaceBefore: CGFloat = cursorY <= margin + 1 ? 0 : 4.0
                ensureSpace(spaceBefore + boxH + 6.0)

                if cursorY > margin + 1 {
                    cursorY += spaceBefore
                }
                if let cgContext {
                    let boxRect = CGRect(x: margin, y: cursorY, width: contentWidth, height: boxH)
                    cgContext.saveGState()
                    cgContext.setFillColor(PDFPalette.calloutFill.cgColor)
                    cgContext.fill(boxRect)
                    cgContext.setFillColor(PDFPalette.tealAccent.cgColor)
                    cgContext.fill(CGRect(x: margin, y: cursorY, width: barW, height: boxH))
                    cgContext.restoreGState()
                    drawAttributed(attr, in: CGRect(x: textX, y: cursorY + padV, width: textW, height: measuredH))
                }
                cursorY += boxH + 6.0

            case let .table(headers, rows, columnRatios):
                let colCount = max(1, columnRatios.count)
                let colWidths = columnRatios.map { CGFloat($0) * contentWidth }
                let cellPadH: CGFloat = 6.0
                let cellPadV: CGFloat = 4.5

                func prepareRow(cells: [String], isHeader: Bool) -> (attrs: [NSAttributedString], height: CGFloat) {
                    var attrs: [NSAttributedString] = []
                    var maxCellTextH: CGFloat = 12.0
                    for col in 0..<colCount {
                        let raw = col < cells.count ? cells[col] : ""
                        let runs = parseInlineRuns(raw)
                        let attr = buildAttributedString(
                            runs: runs,
                            baseSize: 8.8,
                            weight: isHeader ? .bold : .regular,
                            color: isHeader ? PDFPalette.headingDark : PDFPalette.bodyInk,
                            lineSpacing: 2.2
                        )
                        let cellW = max(16, colWidths[col] - (cellPadH * 2.0))
                        let h = measureHeight(attr, maxWidth: cellW)
                        maxCellTextH = max(maxCellTextH, h)
                        attrs.append(attr)
                    }
                    return (attrs, maxCellTextH + (cellPadV * 2.0))
                }

                func drawRow(_ prepared: (attrs: [NSAttributedString], height: CGFloat), fill: NSColor) {
                    if let cgContext {
                        var x = margin
                        for col in 0..<colCount {
                            let w = colWidths[col]
                            let cellRect = CGRect(x: x, y: cursorY, width: w, height: prepared.height)
                            cgContext.saveGState()
                            cgContext.setFillColor(fill.cgColor)
                            cgContext.fill(cellRect)
                            cgContext.setStrokeColor(PDFPalette.tableBorder.cgColor)
                            cgContext.setLineWidth(0.6)
                            cgContext.stroke(cellRect)
                            cgContext.restoreGState()

                            let textRect = CGRect(
                                x: x + cellPadH,
                                y: cursorY + cellPadV,
                                width: max(12, w - (cellPadH * 2.0)),
                                height: prepared.height - (cellPadV * 2.0) + 1.0
                            )
                            drawAttributed(prepared.attrs[col], in: textRect)
                            x += w
                        }
                    }
                    cursorY += prepared.height
                }

                let headerPrepared = prepareRow(cells: headers, isHeader: true)
                let preparedRows = rows.map { prepareRow(cells: $0, isHeader: false) }

                let spaceBefore: CGFloat = cursorY <= margin + 1 ? 0 : 4.0
                let firstBodyH = preparedRows.first?.height ?? 0
                ensureSpace(spaceBefore + headerPrepared.height + min(firstBodyH, 36.0))
                if cursorY > margin + 1 {
                    cursorY += spaceBefore
                }

                drawRow(headerPrepared, fill: PDFPalette.tableHeaderFill)

                for (rowIdx, rowPrepared) in preparedRows.enumerated() {
                    if cursorY > margin && (cursorY + rowPrepared.height) > maxBodyY {
                        advanceToNewPage()
                        drawRow(headerPrepared, fill: PDFPalette.tableHeaderFill)
                    }
                    let rowFill: NSColor = (rowIdx % 2 == 1) ? PDFPalette.tableAltFill : .white
                    drawRow(rowPrepared, fill: rowFill)
                }
                cursorY += 8.0
            }
        }

        endPage()
        return pageNumber
    }

    @MainActor
    private static func drawPDFFooter(
        pageNumber: Int,
        totalPages: Int,
        documentTitle: String,
        isVietnamese: Bool,
        pageSize: NSSize,
        margin: CGFloat,
        contentWidth: CGFloat
    ) {
        let ruleY = pageSize.height - margin - 14.0
        if let cgContext = NSGraphicsContext.current?.cgContext {
            cgContext.saveGState()
            cgContext.setFillColor(PDFPalette.footerRule.cgColor)
            cgContext.fill(CGRect(x: margin, y: ruleY, width: contentWidth, height: 0.6))
            cgContext.restoreGState()
        }

        let leftParagraph = NSMutableParagraphStyle()
        leftParagraph.alignment = .left
        leftParagraph.lineBreakMode = .byTruncatingTail
        let leftAttr = NSAttributedString(
            string: documentTitle,
            attributes: [
                .font: NSFont.systemFont(ofSize: 8.2, weight: .regular),
                .foregroundColor: PDFPalette.mutedInk,
                .paragraphStyle: leftParagraph
            ]
        )
        drawAttributed(leftAttr, in: CGRect(x: margin, y: ruleY + 4.0, width: contentWidth * 0.72, height: 14.0))

        let pageLabel = isVietnamese
            ? "Trang \(pageNumber) / \(max(1, totalPages))"
            : "Page \(pageNumber) / \(max(1, totalPages))"
        let rightParagraph = NSMutableParagraphStyle()
        rightParagraph.alignment = .right
        let rightAttr = NSAttributedString(
            string: pageLabel,
            attributes: [
                .font: NSFont.systemFont(ofSize: 8.2, weight: .medium),
                .foregroundColor: PDFPalette.mutedInk,
                .paragraphStyle: rightParagraph
            ]
        )
        drawAttributed(rightAttr, in: CGRect(x: margin + contentWidth * 0.72, y: ruleY + 4.0, width: contentWidth * 0.28, height: 14.0))
    }

    private static func buildAttributedString(
        runs: [InlineRun],
        baseSize: CGFloat,
        weight: NSFont.Weight,
        color: NSColor,
        lineSpacing: CGFloat
    ) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        paragraph.lineBreakMode = .byWordWrapping

        let baseFont = NSFont.systemFont(ofSize: baseSize, weight: weight)
        let boldFont = NSFont.systemFont(ofSize: baseSize, weight: .bold)
        let italicFont = NSFontManager.shared.convert(baseFont, toHaveTrait: .italicFontMask)
        let boldItalicFont = NSFontManager.shared.convert(boldFont, toHaveTrait: .italicFontMask)
        let codeFont = NSFont.monospacedSystemFont(ofSize: max(7.5, baseSize - 0.8), weight: .regular)

        let result = NSMutableAttributedString()
        for run in runs where !run.text.isEmpty {
            var attrs: [NSAttributedString.Key: Any] = [
                .foregroundColor: color,
                .paragraphStyle: paragraph
            ]
            switch run.style {
            case .plain:
                attrs[.font] = baseFont
            case .bold:
                attrs[.font] = boldFont
            case .italic:
                attrs[.font] = italicFont
            case .boldItalic:
                attrs[.font] = boldItalicFont
            case .code:
                attrs[.font] = codeFont
                attrs[.backgroundColor] = PDFPalette.codeFill
            }
            result.append(NSAttributedString(string: run.text, attributes: attrs))
        }
        return result
    }

    private static func measureHeight(_ attributed: NSAttributedString, maxWidth: CGFloat) -> CGFloat {
        guard attributed.length > 0 else { return 12.0 }
        let bounds = attributed.boundingRect(
            with: NSSize(width: maxWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        return max(12.0, ceil(bounds.height) + 2.0)
    }

    private static func drawAttributed(_ attributed: NSAttributedString, in rect: CGRect) {
        attributed.draw(
            with: rect,
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
    }

    private static func isValidPDFData(_ data: Data) -> Bool {
        guard data.count >= 5,
              let prefix = String(data: data.prefix(5), encoding: .ascii),
              prefix == "%PDF-" else {
            return false
        }
        return (PDFDocument(data: data)?.pageCount ?? 0) >= 1
    }

    // MARK: - OpenXML Word (.docx) Generator (ISO A4)

    private static let docxContentTypesXML = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
      <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
      <Default Extension="xml" ContentType="application/xml"/>
      <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
      <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
      <Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>
    </Types>
    """

    private static let docxRootRelsXML = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
      <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
    </Relationships>
    """

    private static let docxDocumentRelsXML = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
      <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
      <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/>
    </Relationships>
    """

    private static let docxStylesXML = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
      <w:docDefaults>
        <w:rPrDefault>
          <w:rPr>
            <w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:cs="Arial"/>
            <w:color w:val="1F2937"/>
            <w:sz w:val="20"/>
            <w:szCs w:val="20"/>
          </w:rPr>
        </w:rPrDefault>
        <w:pPrDefault>
          <w:pPr>
            <w:spacing w:after="100" w:line="276" w:lineRule="auto"/>
          </w:pPr>
        </w:pPrDefault>
      </w:docDefaults>
      <w:style w:type="paragraph" w:default="1" w:styleId="Normal">
        <w:name w:val="Normal"/>
      </w:style>
    </w:styles>
    """

    private static func buildDocxFooterXML(documentTitle: String, isVietnamese: Bool) -> String {
        let escapedTitle = escapeXML(documentTitle)
        let pageWord = isVietnamese ? "Trang " : "Page "
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:ftr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
          <w:p>
            <w:pPr>
              <w:pBdr>
                <w:top w:val="single" w:sz="4" w:space="6" w:color="E2E8F0"/>
              </w:pBdr>
              <w:tabs>
                <w:tab w:val="right" w:pos="9746"/>
              </w:tabs>
              <w:spacing w:before="40" w:after="0"/>
            </w:pPr>
            <w:r>
              <w:rPr><w:color w:val="64748B"/><w:sz w:val="17"/><w:szCs w:val="17"/></w:rPr>
              <w:t xml:space="preserve">\(escapedTitle)</w:t>
            </w:r>
            <w:r>
              <w:tab/>
            </w:r>
            <w:r>
              <w:rPr><w:color w:val="64748B"/><w:sz w:val="17"/><w:szCs w:val="17"/></w:rPr>
              <w:t xml:space="preserve">\(pageWord)</w:t>
            </w:r>
            <w:fldSimple w:instr="PAGE">
              <w:r><w:rPr><w:color w:val="64748B"/><w:sz w:val="17"/><w:szCs w:val="17"/></w:rPr><w:t>1</w:t></w:r>
            </w:fldSimple>
            <w:r>
              <w:rPr><w:color w:val="64748B"/><w:sz w:val="17"/><w:szCs w:val="17"/></w:rPr>
              <w:t xml:space="preserve"> / </w:t>
            </w:r>
            <w:fldSimple w:instr="NUMPAGES">
              <w:r><w:rPr><w:color w:val="64748B"/><w:sz w:val="17"/><w:szCs w:val="17"/></w:rPr><w:t>1</w:t></w:r>
            </w:fldSimple>
          </w:p>
        </w:ftr>
        """
    }

    private static func buildDocxDocumentXML(blocks: [DocumentBlock]) -> String {
        // ISO A4: 11906 x 16838 twips, 1080 twips (~19mm) margins -> printable width = 9746 twips
        let printableTwips = 9746
        var bodyParts: [String] = []

        for block in blocks {
            switch block {
            case let .heading(level, runs):
                let sizeHalfPts = level == 1 ? 31 : (level == 2 ? 23 : 20)
                let colorHex = level == 1 ? "0F172A" : (level == 2 ? "0F766E" : "1E293B")
                let spaceBefore = level == 1 ? 0 : (level == 2 ? 220 : 150)
                let spaceAfter = level == 1 ? 140 : (level == 2 ? 80 : 60)
                let bottomBorder = level == 1
                    ? "<w:pBdr><w:bottom w:val=\"single\" w:sz=\"12\" w:space=\"6\" w:color=\"0F766E\"/></w:pBdr>"
                    : ""
                let pPr = """
                <w:pPr>
                  <w:keepNext/>
                  \(bottomBorder)
                  <w:spacing w:before="\(spaceBefore)" w:after="\(spaceAfter)" w:line="264" w:lineRule="auto"/>
                </w:pPr>
                """
                let runsXML = docxRunsXML(runs: runs, baseSizeHalfPts: sizeHalfPts, baseBold: true, colorHex: colorHex)
                bodyParts.append("<w:p>\(pPr)\(runsXML)</w:p>")

            case let .paragraph(runs):
                let pPr = "<w:pPr><w:spacing w:before=\"20\" w:after=\"100\" w:line=\"276\" w:lineRule=\"auto\"/></w:pPr>"
                let runsXML = docxRunsXML(runs: runs, baseSizeHalfPts: 20, baseBold: false, colorHex: "1F2937")
                bodyParts.append("<w:p>\(pPr)\(runsXML)</w:p>")

            case let .bullet(level, runs):
                let leftTwips = level == 0 ? 360 : 680
                let hangingTwips = 200
                let bulletChar = level == 0 ? "• " : "◦ "
                let bulletColor = level == 0 ? "0F766E" : "64748B"
                let pPr = """
                <w:pPr>
                  <w:ind w:left="\(leftTwips)" w:hanging="\(hangingTwips)"/>
                  <w:spacing w:before="0" w:after="60" w:line="268" w:lineRule="auto"/>
                </w:pPr>
                """
                let bulletRun = """
                <w:r>
                  <w:rPr><w:b/><w:color w:val="\(bulletColor)"/><w:sz w:val="20"/><w:szCs w:val="20"/></w:rPr>
                  <w:t xml:space="preserve">\(bulletChar)</w:t>
                </w:r>
                """
                let runsXML = docxRunsXML(runs: runs, baseSizeHalfPts: 20, baseBold: false, colorHex: "1F2937")
                bodyParts.append("<w:p>\(pPr)\(bulletRun)\(runsXML)</w:p>")

            case let .quote(runs):
                let pPr = """
                <w:pPr>
                  <w:pBdr>
                    <w:left w:val="single" w:sz="24" w:space="10" w:color="0F766E"/>
                  </w:pBdr>
                  <w:shd w:val="clear" w:color="auto" w:fill="F0FDF9"/>
                  <w:ind w:left="140" w:right="120"/>
                  <w:spacing w:before="80" w:after="110" w:line="272" w:lineRule="auto"/>
                </w:pPr>
                """
                let runsXML = docxRunsXML(runs: runs, baseSizeHalfPts: 20, baseBold: false, colorHex: "0F172A")
                bodyParts.append("<w:p>\(pPr)\(runsXML)</w:p>")

            case let .table(headers, rows, columnRatios):
                let colCount = max(1, columnRatios.count)
                var colTwips = columnRatios.map { max(420, Int((Double(printableTwips) * $0).rounded())) }
                let diff = printableTwips - colTwips.reduce(0, +)
                if !colTwips.isEmpty {
                    colTwips[colTwips.count - 1] += diff
                }

                let gridXML = colTwips.map { "<w:gridCol w:w=\"\($0)\"/>" }.joined()
                let tblPr = """
                <w:tblPr>
                  <w:tblW w:w="\(printableTwips)" w:type="dxa"/>
                  <w:tblLayout w:type="fixed"/>
                  <w:tblBorders>
                    <w:top w:val="single" w:sz="4" w:space="0" w:color="CBD5E1"/>
                    <w:left w:val="single" w:sz="4" w:space="0" w:color="CBD5E1"/>
                    <w:bottom w:val="single" w:sz="4" w:space="0" w:color="CBD5E1"/>
                    <w:right w:val="single" w:sz="4" w:space="0" w:color="CBD5E1"/>
                    <w:insideH w:val="single" w:sz="4" w:space="0" w:color="CBD5E1"/>
                    <w:insideV w:val="single" w:sz="4" w:space="0" w:color="CBD5E1"/>
                  </w:tblBorders>
                  <w:tblCellMar>
                    <w:top w:w="80" w:type="dxa"/>
                    <w:left w:w="110" w:type="dxa"/>
                    <w:bottom w:w="80" w:type="dxa"/>
                    <w:right w:w="110" w:type="dxa"/>
                  </w:tblCellMar>
                </w:tblPr>
                """

                func makeRowXML(cells: [String], isHeader: Bool, fillHex: String?) -> String {
                    let trPr = isHeader
                        ? "<w:trPr><w:tblHeader/><w:cantSplit/></w:trPr>"
                        : "<w:trPr><w:cantSplit/></w:trPr>"
                    var cellsXML: [String] = []
                    for col in 0..<colCount {
                        let raw = col < cells.count ? cells[col] : ""
                        let runs = parseInlineRuns(raw)
                        let width = colTwips[col]
                        let shd = fillHex.map { "<w:shd w:val=\"clear\" w:color=\"auto\" w:fill=\"\($0)\"/>" } ?? ""
                        let tcPr = "<w:tcPr><w:tcW w:w=\"\(width)\" w:type=\"dxa\"/>\(shd)<w:vAlign w:val=\"top\"/></w:tcPr>"
                        let cellPPr = "<w:pPr><w:spacing w:before=\"0\" w:after=\"0\" w:line=\"240\" w:lineRule=\"auto\"/></w:pPr>"
                        let cellRuns = docxRunsXML(
                            runs: runs,
                            baseSizeHalfPts: 18,
                            baseBold: isHeader,
                            colorHex: isHeader ? "0F172A" : "1F2937"
                        )
                        cellsXML.append("<w:tc>\(tcPr)<w:p>\(cellPPr)\(cellRuns)</w:p></w:tc>")
                    }
                    return "<w:tr>\(trPr)\(cellsXML.joined())</w:tr>"
                }

                var rowsXML: [String] = [makeRowXML(cells: headers, isHeader: true, fillHex: "EEF4F5")]
                for (rowIdx, row) in rows.enumerated() {
                    let altFill = (rowIdx % 2 == 1) ? "F8FAFC" : nil
                    rowsXML.append(makeRowXML(cells: row, isHeader: false, fillHex: altFill))
                }

                bodyParts.append("<w:tbl>\(tblPr)<w:tblGrid>\(gridXML)</w:tblGrid>\(rowsXML.joined())</w:tbl>")
                bodyParts.append("<w:p><w:pPr><w:spacing w:before=\"0\" w:after=\"80\"/></w:pPr></w:p>")
            }
        }

        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
          <w:body>
            \(bodyParts.joined(separator: "\n"))
            <w:sectPr>
              <w:footerReference w:type="default" r:id="rId2"/>
              <w:pgSz w:w="11906" w:h="16838"/>
              <w:pgMar w:top="1080" w:right="1080" w:bottom="1080" w:left="1080" w:header="540" w:footer="540" w:gutter="0"/>
            </w:sectPr>
          </w:body>
        </w:document>
        """
    }

    private static func docxRunsXML(
        runs: [InlineRun],
        baseSizeHalfPts: Int,
        baseBold: Bool,
        colorHex: String
    ) -> String {
        guard !runs.isEmpty else {
            return "<w:r><w:t></w:t></w:r>"
        }
        return runs.map { run in
            let safeText = escapeXML(sanitizeXMLText(run.text))
            let isBold = baseBold || run.style == .bold || run.style == .boldItalic
            let isItalic = run.style == .italic || run.style == .boldItalic
            let isCode = run.style == .code

            let size = isCode ? max(16, baseSizeHalfPts - 2) : baseSizeHalfPts
            var rPr = "<w:rPr>"
            if isCode {
                rPr += "<w:rFonts w:ascii=\"Consolas\" w:hAnsi=\"Consolas\" w:cs=\"Courier New\"/>"
                rPr += "<w:shd w:val=\"clear\" w:color=\"auto\" w:fill=\"F1F5F9\"/>"
            }
            if isBold { rPr += "<w:b/>" }
            if isItalic { rPr += "<w:i/>" }
            rPr += "<w:color w:val=\"\(colorHex)\"/><w:sz w:val=\"\(size)\"/><w:szCs w:val=\"\(size)\"/>"
            rPr += "</w:rPr>"

            return "<w:r>\(rPr)<w:t xml:space=\"preserve\">\(safeText)</w:t></w:r>"
        }.joined()
    }

    // MARK: - Markdown Block & Inline AST Parser

    private static func parseBlocks(_ markdown: String) -> [DocumentBlock] {
        let lines = markdown.components(separatedBy: .newlines)
        var blocks: [DocumentBlock] = []
        var idx = 0

        while idx < lines.count {
            let rawLine = lines[idx]
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                idx += 1
                continue
            }

            if trimmed.hasPrefix("### ") {
                blocks.append(.heading(level: 3, runs: parseInlineRuns(String(trimmed.dropFirst(4)))))
                idx += 1
            } else if trimmed.hasPrefix("## ") {
                blocks.append(.heading(level: 2, runs: parseInlineRuns(String(trimmed.dropFirst(3)))))
                idx += 1
            } else if trimmed.hasPrefix("# ") {
                blocks.append(.heading(level: 1, runs: parseInlineRuns(String(trimmed.dropFirst(2)))))
                idx += 1
            } else if trimmed.hasPrefix("> ") {
                blocks.append(.quote(runs: parseInlineRuns(String(trimmed.dropFirst(2)))))
                idx += 1
            } else if let bulletInfo = parseBulletLine(rawLine) {
                blocks.append(.bullet(level: bulletInfo.level, runs: parseInlineRuns(bulletInfo.content)))
                idx += 1
            } else if trimmed.hasPrefix("|") {
                var tableLines: [String] = []
                while idx < lines.count {
                    let row = lines[idx].trimmingCharacters(in: .whitespaces)
                    guard row.hasPrefix("|") else { break }
                    tableLines.append(row)
                    idx += 1
                }
                if let table = parseTable(tableLines) {
                    blocks.append(table)
                }
            } else {
                blocks.append(.paragraph(runs: parseInlineRuns(trimmed)))
                idx += 1
            }
        }

        return blocks
    }

    private static func parseBulletLine(_ rawLine: String) -> (level: Int, content: String)? {
        var leadingSpaces = 0
        for ch in rawLine {
            if ch == " " {
                leadingSpaces += 1
            } else if ch == "\t" {
                leadingSpaces += 4
            } else {
                break
            }
        }
        let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
        let level = leadingSpaces >= 2 ? 1 : 0

        for prefix in ["- ", "• ", "* "] {
            if trimmed.hasPrefix(prefix) {
                return (level, String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces))
            }
        }
        if level == 1, let range = trimmed.range(of: #"^\d+[\.\)]\s+"#, options: .regularExpression) {
            return (1, String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespaces))
        }
        return nil
    }

    private static func parseTable(_ rawLines: [String]) -> DocumentBlock? {
        let parsedRows = rawLines.map { line -> [String] in
            var cells = line.split(separator: "|", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            if cells.first?.isEmpty == true { cells.removeFirst() }
            if cells.last?.isEmpty == true { cells.removeLast() }
            return cells
        }
        guard !parsedRows.isEmpty else { return nil }

        let headers = parsedRows[0]
        var bodyRows: [[String]] = []
        for (i, row) in parsedRows.enumerated() where i > 0 {
            let isSeparator = row.allSatisfy { cell in
                cell.replacingOccurrences(of: "-", with: "")
                    .replacingOccurrences(of: ":", with: "")
                    .trimmingCharacters(in: .whitespaces)
                    .isEmpty
            }
            if !isSeparator {
                bodyRows.append(row)
            }
        }

        let colCount = max(1, max(headers.count, bodyRows.map(\.count).max() ?? headers.count))
        let ratios = computeColumnRatios(headers: headers, colCount: colCount)
        return .table(headers: headers, rows: bodyRows, columnRatios: ratios)
    }

    private static func computeColumnRatios(headers: [String], colCount: Int) -> [Double] {
        switch colCount {
        case 1:
            return [1.0]
        case 2:
            return [0.28, 0.72]
        case 3:
            return [0.28, 0.36, 0.36]
        case 4:
            return [0.08, 0.42, 0.24, 0.26]
        case 5:
            // STT | Hạng mục công việc | Người phụ trách (PIC) | Thời hạn | Ghi chú
            return [0.07, 0.35, 0.18, 0.14, 0.26]
        default:
            return Array(repeating: 1.0 / Double(colCount), count: colCount)
        }
    }

    private static func parseInlineRuns(_ text: String) -> [InlineRun] {
        let cleaned = text.replacingOccurrences(of: "\\|", with: "|")
        var runs: [InlineRun] = []
        var buffer = ""
        var idx = cleaned.startIndex

        func flushPlain() {
            if !buffer.isEmpty {
                runs.append(InlineRun(text: buffer, style: .plain))
                buffer = ""
            }
        }

        while idx < cleaned.endIndex {
            // 1. Code span `...`
            if cleaned[idx] == "`",
               let end = cleaned[cleaned.index(after: idx)...].firstIndex(of: "`") {
                flushPlain()
                let inner = String(cleaned[cleaned.index(after: idx)..<end])
                if !inner.isEmpty {
                    runs.append(InlineRun(text: inner, style: .code))
                }
                idx = cleaned.index(after: end)
                continue
            }

            // 2. Bold italic ***...***
            if cleaned[idx...].hasPrefix("***"),
               let afterStart = cleaned.index(idx, offsetBy: 3, limitedBy: cleaned.endIndex),
               let endRange = cleaned[afterStart...].range(of: "***") {
                flushPlain()
                let inner = String(cleaned[afterStart..<endRange.lowerBound])
                if !inner.isEmpty {
                    runs.append(InlineRun(text: inner, style: .boldItalic))
                }
                idx = endRange.upperBound
                continue
            }

            // 3. Bold **...**
            if cleaned[idx...].hasPrefix("**"),
               let afterStart = cleaned.index(idx, offsetBy: 2, limitedBy: cleaned.endIndex),
               let endRange = cleaned[afterStart...].range(of: "**") {
                flushPlain()
                let inner = String(cleaned[afterStart..<endRange.lowerBound])
                if !inner.isEmpty {
                    runs.append(InlineRun(text: inner, style: .bold))
                }
                idx = endRange.upperBound
                continue
            }

            // 4. Underscore italic _..._ (only on word/space boundaries so snake_case stays literal)
            if cleaned[idx] == "_",
               isOpeningUnderscore(in: cleaned, at: idx),
               let afterStart = cleaned.index(idx, offsetBy: 1, limitedBy: cleaned.endIndex),
               let end = findClosingUnderscore(in: cleaned, from: afterStart) {
                flushPlain()
                let inner = String(cleaned[afterStart..<end])
                if !inner.isEmpty {
                    runs.append(InlineRun(text: inner, style: .italic))
                }
                idx = cleaned.index(after: end)
                continue
            }

            // 5. Star italic *...*
            if cleaned[idx] == "*",
               let afterStart = cleaned.index(idx, offsetBy: 1, limitedBy: cleaned.endIndex),
               afterStart < cleaned.endIndex,
               cleaned[afterStart] != " ",
               let end = cleaned[afterStart...].firstIndex(of: "*") {
                flushPlain()
                let inner = String(cleaned[afterStart..<end])
                if !inner.isEmpty {
                    runs.append(InlineRun(text: inner, style: .italic))
                }
                idx = cleaned.index(after: end)
                continue
            }

            buffer.append(cleaned[idx])
            idx = cleaned.index(after: idx)
        }

        flushPlain()
        return runs
    }

    private static func isOpeningUnderscore(in text: String, at idx: String.Index) -> Bool {
        if idx == text.startIndex { return true }
        let prev = text[text.index(before: idx)]
        return prev.isWhitespace || "([\"'".contains(prev)
    }

    private static func findClosingUnderscore(in text: String, from start: String.Index) -> String.Index? {
        var cursor = start
        while cursor < text.endIndex {
            if text[cursor] == "_" {
                let nextIdx = text.index(after: cursor)
                if nextIdx == text.endIndex {
                    return cursor
                }
                let nextChar = text[nextIdx]
                if nextChar.isWhitespace || ".,;:!?)]\"'".contains(nextChar) {
                    return cursor
                }
            }
            cursor = text.index(after: cursor)
        }
        return nil
    }

    // MARK: - HTML Serialization Helpers

    private static func blocksToHTML(_ blocks: [DocumentBlock]) -> String {
        var htmlLines: [String] = []
        var openListLevel: Int?

        func closeLists() {
            if let level = openListLevel {
                if level == 1 {
                    htmlLines.append("</ul>")
                }
                htmlLines.append("</ul>")
                openListLevel = nil
            }
        }

        for block in blocks {
            switch block {
            case let .heading(level, runs):
                closeLists()
                htmlLines.append("<h\(level)>\(runsToHTML(runs))</h\(level)>")
            case let .paragraph(runs):
                closeLists()
                htmlLines.append("<p>\(runsToHTML(runs))</p>")
            case let .quote(runs):
                closeLists()
                htmlLines.append("<blockquote><p>\(runsToHTML(runs))</p></blockquote>")
            case let .bullet(level, runs):
                if openListLevel == nil {
                    htmlLines.append("<ul>")
                    if level == 1 {
                        htmlLines.append("<ul class=\"nested\">")
                    }
                    openListLevel = level
                } else if openListLevel == 0 && level == 1 {
                    htmlLines.append("<ul class=\"nested\">")
                    openListLevel = 1
                } else if openListLevel == 1 && level == 0 {
                    htmlLines.append("</ul>")
                    openListLevel = 0
                }
                htmlLines.append("<li>\(runsToHTML(runs))</li>")
            case let .table(headers, rows, columnRatios):
                closeLists()
                htmlLines.append(tableToHTML(headers: headers, rows: rows, columnRatios: columnRatios))
            }
        }

        closeLists()
        return htmlLines.joined(separator: "\n")
    }

    private static func tableToHTML(headers: [String], rows: [[String]], columnRatios: [Double]) -> String {
        let colCount = max(1, columnRatios.count)
        let colGroup = columnRatios
            .map { "<col style=\"width: \(Int(($0 * 100.0).rounded()))%\"/>" }
            .joined()
        var out: [String] = ["<table>", "<colgroup>\(colGroup)</colgroup>", "<thead><tr>"]
        for col in 0..<colCount {
            let cell = col < headers.count ? headers[col] : ""
            out.append("<th>\(runsToHTML(parseInlineRuns(cell)))</th>")
        }
        out.append("</tr></thead>")

        if !rows.isEmpty {
            out.append("<tbody>")
            for row in rows {
                out.append("<tr>")
                for col in 0..<colCount {
                    let val = col < row.count ? row[col] : ""
                    out.append("<td>\(runsToHTML(parseInlineRuns(val)))</td>")
                }
                out.append("</tr>")
            }
            out.append("</tbody>")
        }
        out.append("</table>")
        return out.joined(separator: "\n")
    }

    private static func runsToHTML(_ runs: [InlineRun]) -> String {
        runs.map { run in
            let escaped = escapeXML(run.text)
            switch run.style {
            case .plain: return escaped
            case .bold: return "<strong>\(escaped)</strong>"
            case .italic: return "<em>\(escaped)</em>"
            case .boldItalic: return "<strong><em>\(escaped)</em></strong>"
            case .code: return "<code>\(escaped)</code>"
            }
        }.joined()
    }

    // MARK: - String & Language Utilities

    private static func isVietnameseDocument(markdown: String, title: String) -> Bool {
        title.localizedCaseInsensitiveContains("Biên bản")
            || markdown.contains("# BIÊN BẢN CUỘC HỌP")
            || markdown.contains("## I. Thông tin chung")
    }

    private static func sanitizeXMLText(_ text: String) -> String {
        String(text.unicodeScalars.filter { scalar in
            let v = scalar.value
            return v == 0x09 || v == 0x0A || v == 0x0D || v >= 0x20
        })
    }

    private static func escapeXML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

// MARK: - Pure-Swift PKZIP Archive Writer (for OpenXML .docx)

private enum MiniZipWriter {
    private static let crc32Table: [UInt32] = {
        (0..<256).map { i -> UInt32 in
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
            }
            return c
        }
    }()

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            let idx = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = crc32Table[idx] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }

    static func buildArchive(entries: [(String, Data)]) -> Data {
        var archive = Data()
        var centralDirectory = Data()

        let utf8Flag: UInt16 = 0x0800
        let dosTime: UInt16 = 0x0000
        let dosDate: UInt16 = 0x5421 // 2022-01-01 valid MS-DOS date

        for (path, payload) in entries {
            let nameData = Data(path.utf8)
            let checksum = crc32(payload)
            let size = UInt32(payload.count)
            let localOffset = UInt32(archive.count)

            // Local file header (30 bytes + name + payload)
            archive.appendLE(UInt32(0x04034B50))
            archive.appendLE(UInt16(20)) // version needed: 2.0
            archive.appendLE(utf8Flag)
            archive.appendLE(UInt16(0))  // compression: stored (uncompressed)
            archive.appendLE(dosTime)
            archive.appendLE(dosDate)
            archive.appendLE(checksum)
            archive.appendLE(size)
            archive.appendLE(size)
            archive.appendLE(UInt16(nameData.count))
            archive.appendLE(UInt16(0))  // extra field length
            archive.append(nameData)
            archive.append(payload)

            // Central directory header (46 bytes + name)
            centralDirectory.appendLE(UInt32(0x02014B50))
            centralDirectory.appendLE(UInt16(20)) // version made by
            centralDirectory.appendLE(UInt16(20)) // version needed
            centralDirectory.appendLE(utf8Flag)
            centralDirectory.appendLE(UInt16(0))  // compression: stored
            centralDirectory.appendLE(dosTime)
            centralDirectory.appendLE(dosDate)
            centralDirectory.appendLE(checksum)
            centralDirectory.appendLE(size)
            centralDirectory.appendLE(size)
            centralDirectory.appendLE(UInt16(nameData.count))
            centralDirectory.appendLE(UInt16(0))  // extra length
            centralDirectory.appendLE(UInt16(0))  // comment length
            centralDirectory.appendLE(UInt16(0))  // disk start
            centralDirectory.appendLE(UInt16(0))  // internal attrs
            centralDirectory.appendLE(UInt32(0))  // external attrs
            centralDirectory.appendLE(localOffset)
            centralDirectory.append(nameData)
        }

        let cdOffset = UInt32(archive.count)
        let cdSize = UInt32(centralDirectory.count)
        let entryCount = UInt16(entries.count)

        archive.append(centralDirectory)

        // End of central directory record (22 bytes)
        archive.appendLE(UInt32(0x06054B50))
        archive.appendLE(UInt16(0))
        archive.appendLE(UInt16(0))
        archive.appendLE(entryCount)
        archive.appendLE(entryCount)
        archive.appendLE(cdSize)
        archive.appendLE(cdOffset)
        archive.appendLE(UInt16(0))

        return archive
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        var v = value.littleEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }

    mutating func appendLE(_ value: UInt32) {
        var v = value.littleEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }
}
