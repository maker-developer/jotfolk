#if os(iOS)
import JotfolkCore
import JotfolkDesign
import SwiftUI
import UIKit

/// The slides, small and in order: under the canvas, or down its side. Hold one for what can be
/// done with it, or carry it to another place.
struct DeckStrip: UIViewRepresentable {
    let model: DeckModel
    let isAcross: Bool

    func makeCoordinator() -> Coordinator { Coordinator(model, isAcross) }

    func makeUIView(context: Context) -> UICollectionView {
        let view = UICollectionView(frame: .zero, collectionViewLayout: context.coordinator.layout())
        view.backgroundColor = .clear
        view.showsHorizontalScrollIndicator = false
        view.showsVerticalScrollIndicator = false
        view.contentInsetAdjustmentBehavior = .never
        view.delegate = context.coordinator
        view.dragDelegate = context.coordinator
        view.dropDelegate = context.coordinator
        view.dragInteractionEnabled = model.canEdit
        view.alwaysBounceHorizontal = isAcross
        view.alwaysBounceVertical = !isAcross
        context.coordinator.attach(view)
        return view
    }

    func updateUIView(_ view: UICollectionView, context: Context) { context.coordinator.update(model.state.order, model.current, view) }

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDelegateFlowLayout, UICollectionViewDragDelegate, UICollectionViewDropDelegate {
        private let model: DeckModel
        private let isAcross: Bool
        private var source: UICollectionViewDiffableDataSource<Int, UUID>?
        private var current: UUID?

        init(_ model: DeckModel, _ isAcross: Bool) {
            self.model = model
            self.isAcross = isAcross
        }

        func layout() -> UICollectionViewFlowLayout {
            let layout = UICollectionViewFlowLayout()
            layout.scrollDirection = isAcross ? .horizontal : .vertical
            layout.minimumLineSpacing = isAcross ? 6 : 8
            layout.minimumInteritemSpacing = 0
            layout.sectionInset = isAcross ? UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12) : UIEdgeInsets(top: 12, left: 0, bottom: 12, right: 0)
            return layout
        }

        func attach(_ view: UICollectionView) {
            let model = model, isAcross = isAcross
            let cell = UICollectionView.CellRegistration<UICollectionViewCell, UUID> { cell, _, id in
                cell.contentConfiguration = UIHostingConfiguration { DeckStripCell(model: model, id: id, isAcross: isAcross) }.margins(.all, 0)
                cell.backgroundConfiguration = .clear()
            }
            source = UICollectionViewDiffableDataSource(collectionView: view) { view, path, id in view.dequeueConfiguredReusableCell(using: cell, for: path, item: id) }
        }

        func update(_ order: [UUID], _ current: UUID, _ view: UICollectionView) {
            guard let source else { return }
            if source.snapshot().itemIdentifiers != order {
                var new = NSDiffableDataSourceSnapshot<Int, UUID>()
                new.appendSections([0])
                new.appendItems(order)
                source.apply(new, animatingDifferences: self.current != nil && !UIAccessibility.isReduceMotionEnabled)
            }
            guard current != self.current else { return }
            let isFirst = self.current == nil
            self.current = current
            guard let path = source.indexPath(for: current) else { return }
            DispatchQueue.main.async { view.scrollToItem(at: path, at: self.isAcross ? .centeredHorizontally : .centeredVertically, animated: !isFirst && !UIAccessibility.isReduceMotionEnabled) }
        }

        func collectionView(_ view: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt path: IndexPath) -> CGSize {
            let ratio = model.setup.shape.width / model.setup.shape.height
            if isAcross {
                let tall = view.bounds.height - 26
                return CGSize(width: tall * ratio + 7, height: view.bounds.height)
            }
            let wide = view.bounds.width
            return CGSize(width: wide, height: (wide - 41) / ratio + 7)
        }

        func collectionView(_ view: UICollectionView, didSelectItemAt path: IndexPath) {
            view.deselectItem(at: path, animated: false)
            guard let id = source?.itemIdentifier(for: path) else { return }
            if id == model.current { model.selection = [] } else { model.show(id); Haptics.tick() }
        }

        // MARK: Held

        func collectionView(_ view: UICollectionView, contextMenuConfigurationForItemsAt paths: [IndexPath], point: CGPoint) -> UIContextMenuConfiguration? {
            guard model.canEdit, let path = paths.first, let id = source?.itemIdentifier(for: path) else { return nil }
            let model = model
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
                func action(_ title: String, _ symbol: String, isDestructive: Bool = false, _ run: @escaping () -> Void) -> UIAction {
                    UIAction(title: title, image: UIImage(systemName: symbol), attributes: isDestructive ? .destructive : []) { _ in run() }
                }
                let isHidden = model.slide(id).isHidden
                var all = [action(String(localized: "Duplicate"), "plus.square.on.square") { model.duplicate(id) }, action(String(localized: "Copy"), "doc.on.doc") { model.copy(id) }]
                if model.canPaste { all.append(action(String(localized: "Paste"), "doc.on.clipboard") { model.show(id); model.paste() }) }
                all.append(action(isHidden ? String(localized: "Show When Presenting") : String(localized: "Skip When Presenting"), isHidden ? "eye" : "eye.slash") { model.hide(id) })
                return UIMenu(children: all + [UIMenu(options: .displayInline, children: [action(String(localized: "Delete"), "trash", isDestructive: true) { model.delete(id) }])])
            }
        }

        // MARK: Carried

        func collectionView(_ view: UICollectionView, itemsForBeginning session: any UIDragSession, at path: IndexPath) -> [UIDragItem] {
            guard model.canEdit, let id = source?.itemIdentifier(for: path) else { return [] }
            let item = UIDragItem(itemProvider: NSItemProvider())
            item.localObject = id
            return [item]
        }

        func collectionView(_ view: UICollectionView, dragPreviewParametersForItemAt path: IndexPath) -> UIDragPreviewParameters? {
            let parameters = UIDragPreviewParameters()
            parameters.backgroundColor = .clear
            return parameters
        }

        func collectionView(_ view: UICollectionView, dropSessionDidUpdate session: any UIDropSession, withDestinationIndexPath path: IndexPath?) -> UICollectionViewDropProposal {
            guard session.localDragSession?.items.first?.localObject is UUID, view.hasActiveDrag else { return UICollectionViewDropProposal(operation: .cancel) }
            return UICollectionViewDropProposal(operation: .move, intent: .insertAtDestinationIndexPath)
        }

        func collectionView(_ view: UICollectionView, performDropWith coordinator: any UICollectionViewDropCoordinator) {
            guard let item = coordinator.items.first, let id = item.dragItem.localObject as? UUID else { return }
            let place = coordinator.destinationIndexPath?.item ?? model.state.order.count - 1
            model.move(id, to: place)
            if let path = source?.indexPath(for: id) { coordinator.drop(item.dragItem, toItemAt: path) }
            Haptics.tick()
        }
    }
}

private struct DeckStripCell: View {
    let model: DeckModel
    let id: UUID
    let isAcross: Bool

    var body: some View {
        let number = (model.state.order.firstIndex(of: id) ?? 0) + 1, isOn = model.current == id, slide = model.slide(id)
        let label = Text(verbatim: "\(number)")
            .font(.system(size: Theme.Size.note, weight: isOn ? .semibold : .regular, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(isOn ? Theme.accent : Theme.graphite)
        GeometryReader { room in
            let ratio = model.setup.shape.width / model.setup.shape.height
            if isAcross {
                VStack(spacing: 1) {
                    face(slide, isOn, max(20, room.size.width - 7))
                    label.frame(height: 14)
                }
                .frame(maxHeight: .infinity)
            } else {
                HStack(spacing: 2) {
                    label.frame(width: 22)
                    face(slide, isOn, max(20, (room.size.height - 7) * ratio))
                }
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(slide.name.isEmpty ? Text("Slide \(number)") : Text("Slide \(number): \(slide.name)"))
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }

    private func face(_ slide: Slide, _ isOn: Bool, _ width: CGFloat) -> some View {
        SlideThumb(shot: model.shot(id), width: width)
            .opacity(slide.isHidden ? 0.35 : 1)
            .overlay { if slide.isHidden { Image(systemName: "eye.slash").font(.system(size: Theme.Size.label, weight: .semibold)).foregroundStyle(Theme.ink) } }
            .slideEdge(isOn: isOn, corner: 5)
    }
}
#endif
