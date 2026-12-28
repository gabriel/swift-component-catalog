import SwiftUI

/// Wraps subviews onto new rows and centers each one within its row.
public struct WrappingHStackLayout: Layout {
  private let horizontalSpacing: CGFloat
  private let verticalSpacing: CGFloat

  public init(spacing: CGFloat) {
    self.init(horizontalSpacing: spacing, verticalSpacing: spacing)
  }

  init(horizontalSpacing: CGFloat, verticalSpacing: CGFloat) {
    self.horizontalSpacing = horizontalSpacing
    self.verticalSpacing = verticalSpacing
  }

  public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    arrangement(width: proposal.width, subviews: subviews).size
  }

  public func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    let layout = arrangement(width: bounds.width, subviews: subviews)
    for (subview, item) in zip(subviews, layout.items) {
      subview.place(
        at: CGPoint(x: bounds.minX + item.origin.x, y: bounds.minY + item.origin.y),
        anchor: .topLeading,
        proposal: item.proposal
      )
    }
  }

  private func arrangement(width: CGFloat?, subviews: Subviews) -> (
    size: CGSize, items: [(origin: CGPoint, proposal: ProposedViewSize)]
  ) {
    let availableWidth = width ?? .infinity
    var items: [(origin: CGPoint, proposal: ProposedViewSize)] = []
    var x: CGFloat = 0
    var y: CGFloat = 0
    var rowHeight: CGFloat = 0
    var contentWidth: CGFloat = 0
    var heights: [CGFloat] = []
    var rowStart = 0

    func centerRow() {
      for index in rowStart..<items.count {
        items[index].origin.y += (rowHeight - heights[index]) / 2
      }
      rowStart = items.count
    }

    for subview in subviews {
      // Move whole items to the next line. Only wrap within an item if
      // it cannot fit on a line by itself.
      var proposal = ProposedViewSize.unspecified
      var size = subview.sizeThatFits(proposal)
      if size.width > availableWidth {
        proposal.width = availableWidth
        size = subview.sizeThatFits(proposal)
      }
      if x > 0, x + size.width > availableWidth {
        centerRow()
        x = 0
        y += rowHeight + verticalSpacing
        rowHeight = 0
      }
      items.append((CGPoint(x: x, y: y), proposal))
      heights.append(size.height)
      contentWidth = max(contentWidth, x + size.width)
      x += size.width + horizontalSpacing
      rowHeight = max(rowHeight, size.height)
    }
    centerRow()
    return (
      CGSize(width: availableWidth.isFinite ? availableWidth : contentWidth, height: y + rowHeight),
      items
    )
  }
}
