//
//  FilePdfPages.swift
//  URnetwork
//
//  The pages of a PDF file, drawn by the system. It only draws: a form is filled
//  beside it, and a link or a button within the file does nothing, since the file
//  is someone else's.
//

import PDFKit
import SwiftUI

/// The shown pages, for what lies over them.
final class FilePdfPages: ObservableObject {
    struct Place: Equatable {
        /// from 0
        let page: Int
        /// from the top left of the page as it is shown
        let point: CGPoint
    }

    fileprivate weak var view: PDFView?

    /// What page is under a point of the view, from its top left.
    func place(at point: CGPoint) -> Place? {
        guard let view, let document = view.document else { return nil }
        let own = turned(point, in: view)
        guard let page = view.page(for: own, nearest: true) else { return nil }
        return place(own, on: page, document, view)
    }

    /// The points of one drawing, all on the page under `middle`.
    func places(_ lines: [[CGPoint]], middle: CGPoint) -> (page: Int, lines: [[CGPoint]])? {
        guard let view, let document = view.document,
              let page = view.page(for: turned(middle, in: view), nearest: true) else { return nil }
        let index = document.index(for: page)
        guard index != NSNotFound else { return nil }
        return (index, lines.map { line in
            line.compactMap { place(turned($0, in: view), on: page, document, view)?.point }
        })
    }

    func go(to field: FileDocument.PdfField) {
        guard let view, let page = view.document?.page(at: field.page) else { return }
        let point = FilePdfPlaces.own(field.box.origin, box: page.bounds(for: view.displayBox), rotation: page.rotation)
        view.go(to: PDFDestination(page: page, at: point))
    }

    func go(to index: Int) {
        guard let view, let page = view.document?.page(at: index) else { return }
        view.go(to: page)
    }

    private func place(_ own: CGPoint, on page: PDFPage, _ document: PDFDocument, _ view: PDFView) -> Place? {
        let index = document.index(for: page)
        guard index != NSNotFound else { return nil }
        let point = FilePdfPlaces.shown(
            view.convert(own, to: page), box: page.bounds(for: view.displayBox), rotation: page.rotation
        )
        return Place(page: index, point: point)
    }

    /// A Mac's view may count from the bottom.
    private func turned(_ point: CGPoint, in view: PDFView) -> CGPoint {
        #if os(macOS)
        return view.isFlipped ? point : CGPoint(x: point.x, y: view.bounds.height - point.y)
        #else
        return point
        #endif
    }
}

struct FilePdfPagesView {
    let content: Data
    /// another file once it rose
    let revision: Int64
    let pages: FilePdfPages
    /// a tap on a place, nil where none is waited for
    let onTap: ((FilePdfPages.Place) -> Void)?

    fileprivate func make(_ coordinator: Coordinator) -> PDFView {
        let view = PDFView()
        view.displayMode = .singlePageContinuous
        view.displayBox = .cropBox
        view.autoScales = true
        // no address in the text is made a link
        view.enableDataDetectors = false
        view.delegate = coordinator
        pages.view = view
        return view
    }

    fileprivate func update(_ view: PDFView, _ coordinator: Coordinator) {
        coordinator.onTap = onTap
        coordinator.pages = pages
        pages.view = view
        guard coordinator.revision != revision else { return }
        coordinator.revision = revision
        // the person stays where they read
        let index = view.currentPage.flatMap { view.document?.index(for: $0) }
        let point = view.currentDestination?.point
        let document = PDFDocument(data: content)
        document.map(Self.quiet)
        view.document = document
        if let index, let page = document?.page(at: index) {
            view.go(to: PDFDestination(page: page, at: point ?? CGPoint(x: 0, y: page.bounds(for: .cropBox).maxY)))
        }
    }

    /// Takes every act out of the file's own links, buttons and fields.
    private static func quiet(_ document: PDFDocument) {
        for index in 0..<document.pageCount {
            for annotation in document.page(at: index)?.annotations ?? [] {
                annotation.action = nil
                annotation.url = nil
                annotation.isReadOnly = true
            }
        }
    }

    final class Coordinator: NSObject, PDFViewDelegate {
        fileprivate var revision: Int64?
        fileprivate var pages: FilePdfPages?
        fileprivate var onTap: ((FilePdfPages.Place) -> Void)?

        /// A link that is left all the same leads nowhere.
        func pdfViewWillClick(onLink sender: PDFView, with url: URL) {}
        func pdfViewOpenPDF(_ sender: PDFView, forRemoteGoToAction action: PDFActionRemoteGoTo) {}

        fileprivate func tapped(at point: CGPoint) {
            if let onTap, let place = pages?.place(at: point) { onTap(place) }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
}

#if os(iOS)
extension FilePdfPagesView: UIViewRepresentable {
    func makeUIView(context: Context) -> PDFView {
        let view = make(context.coordinator)
        view.backgroundColor = .clear
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = context.coordinator
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) { update(view, context.coordinator) }
}

extension FilePdfPagesView.Coordinator: UIGestureRecognizerDelegate {
    @objc fileprivate func tap(_ tap: UITapGestureRecognizer) { tapped(at: tap.location(in: tap.view)) }

    func gestureRecognizer(
        _ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool { true }
}

#elseif os(macOS)
extension FilePdfPagesView: NSViewRepresentable {
    func makeNSView(context: Context) -> PDFView {
        let view = make(context.coordinator)
        view.backgroundColor = .clear
        let click = NSClickGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.click(_:)))
        click.delaysPrimaryMouseButtonEvents = false
        view.addGestureRecognizer(click)
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) { update(view, context.coordinator) }
}

extension FilePdfPagesView.Coordinator {
    @objc fileprivate func click(_ click: NSClickGestureRecognizer) {
        guard let view = click.view else { return }
        let point = click.location(in: view)
        tapped(at: view.isFlipped ? point : CGPoint(x: point.x, y: view.bounds.height - point.y))
    }
}
#endif
