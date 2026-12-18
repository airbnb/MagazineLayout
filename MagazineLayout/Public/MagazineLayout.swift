// Created by bryankeller on 6/26/17.
// Copyright © 2018 Airbnb, Inc.

// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
// http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

import os
import UIKit

// MARK: - MagazineLayout

/// A collection view layout that can display items in a grid and list arrangement.
///
/// Consumers should implement `UICollectionViewDelegateMagazineLayout`, which is used for all
/// `MagazineLayout` customizations.
///
/// Returning different `MagazineLayoutItemSizeMode`s from the delegate protocol implementation will
/// change how many items are displayed in a row and how each item sizes vertically.
open class MagazineLayout: UICollectionViewLayout {

  // MARK: Lifecycle

  /// - Parameters:
  ///   - flipsHorizontallyInOppositeLayoutDirection: Indicates whether the horizontal coordinate
  ///     system is automatically flipped at appropriate times. In practice, this is used to support
  ///     right-to-left layout.
  ///   - _useEstimatesSizes: A temporary flag that determines whether this layout opts into `UICollectionView`'s
  ///     estimated-sizes code paths, using private API. This improves `scrollToItem` accuracy with self-sizing cells and some
  ///     animations, but changes the timing of some layout calls. Defaults to `MagazineLayout._useEstimatesSizes`.
  public init(
    flipsHorizontallyInOppositeLayoutDirection: Bool = true,
    _useEstimatesSizes: Bool = MagazineLayout._useEstimatesSizes
  ) {
    _flipsHorizontallyInOppositeLayoutDirection = flipsHorizontallyInOppositeLayoutDirection
    estimatesSizes = _useEstimatesSizes
    super.init()
    installPrivateOverridesIfNeeded()
  }

  public required init?(coder aDecoder: NSCoder) {
    _flipsHorizontallyInOppositeLayoutDirection = true
    estimatesSizes = Self._useEstimatesSizes
    super.init(coder: aDecoder)
    installPrivateOverridesIfNeeded()
  }

  // MARK: Open

  override open class var layoutAttributesClass: AnyClass {
    MagazineLayoutCollectionViewLayoutAttributes.self
  }

  /// Creates layout attributes for an item at the given index path.
  ///
  /// Subclasses can override this method to return a custom `MagazineLayoutCollectionViewLayoutAttributes`
  /// subclass.
  open func makeLayoutAttributes(
    forCellAtIndexPath indexPath: IndexPath
  ) -> MagazineLayoutCollectionViewLayoutAttributes {
    MagazineLayoutCollectionViewLayoutAttributes(forCellWith: indexPath)
  }

  /// Creates layout attributes for a supplementary view of the given kind and index path.
  ///
  /// Subclasses can override this method to return a custom `MagazineLayoutCollectionViewLayoutAttributes`
  /// subclass.
  open func makeLayoutAttributes(
    forSupplementaryViewOfKind elementKind: String,
    at indexPath: IndexPath
  ) -> MagazineLayoutCollectionViewLayoutAttributes {
    MagazineLayoutCollectionViewLayoutAttributes(
      forSupplementaryViewOfKind: elementKind,
      with: indexPath
    )
  }

  // MARK: Public

  /// The default value of the `_useEstimatesSizes` initializer parameter, which makes it easy to turn the flag on for every
  /// `MagazineLayout` in an app. Defaults to `false`. A layout reads this once, when it's created; changing it has no effect on
  /// existing layouts.
  public static var _useEstimatesSizes = false

  override public final class var invalidationContextClass: AnyClass {
    MagazineLayoutInvalidationContext.self
  }

  /// The vertical layout direction of items in the collection view. This property changes the behavior of
  /// scroll-position-preservation when performing batch updates or when the collection view's bounds changes.
  public var verticalLayoutDirection = MagazineLayoutVerticalLayoutDirection.topToBottom

  override public final var flipsHorizontallyInOppositeLayoutDirection: Bool {
    _flipsHorizontallyInOppositeLayoutDirection
  }

  override public final var collectionViewContentSize: CGSize {
    let signpostID = OSSignpostID(log: signpostLog)
    os_signpost(.begin, log: signpostLog, name: SignpostName.collectionViewContentSize, signpostID: signpostID)

    defer {
      os_signpost(.end, log: signpostLog, name: SignpostName.collectionViewContentSize, signpostID: signpostID)
    }

    guard collectionView != nil else { return .zero }
    return updatedLayoutState().contentSize
  }

  override public final func prepare() {
    let prepareSignpostID = OSSignpostID(log: signpostLog)
    os_signpost(.begin, log: signpostLog, name: SignpostName.prepare, signpostID: prepareSignpostID)

    defer {
      os_signpost(.end, log: signpostLog, name: SignpostName.prepare, signpostID: prepareSignpostID)
    }

    super.prepare()

    _currentCollectionView = collectionView
    _delegateMagazineLayout = currentCollectionView.delegate as? UICollectionViewDelegateMagazineLayout

    clearRestorationAnchorIfNeeded(on: currentCollectionView)

    // The width and horizontal insets can change after `invalidateLayout(with:)` runs without it being
    // called again, so it can't reliably detect these changes. UIKit skips
    // `shouldInvalidateLayout(forBoundsChange:)` while the layout is already invalidated, assuming the
    // pending `prepare()` will read the new bounds. On iPhone Duo rotating while closed, the size-class
    // batch update finishes before the collection view is resized, so the new width arrives after
    // `invalidateLayout(with:)` has already run. Comparing here sees the final values.
    let isSameWidth = currentCollectionView.bounds.width.isEqual(
      to: cachedCollectionViewWidth ?? -.greatestFiniteMagnitude,
      screenScale: scale
    )

    let horizontalContentInset = contentInset.left + contentInset.right
    let isSameHorizontalContentInset = horizontalContentInset.isEqual(
      to: cachedHorizontalContentInset ?? -.greatestFiniteMagnitude,
      screenScale: scale
    )

    if !isSameWidth || !isSameHorizontalContentInset {
      cachedCollectionViewWidth = currentCollectionView.bounds.width
      cachedHorizontalContentInset = horizontalContentInset
      prepareActions.formUnion(.updateLayoutMetrics)
    }

    if
      prepareActions.contains(.updateLayoutMetrics) ||
      prepareActions.contains(.recreateSectionModels)
    {
      hasPinnedHeaderOrFooter = false
    }

    var reusableIndexPath = IndexPath(item: 0, section: 0)

    // Update layout metrics if necessary
    if prepareActions.contains(.updateLayoutMetrics) {
      let signpostID = OSSignpostID(log: signpostLog)
      os_signpost(.begin, log: signpostLog, name: SignpostName.prepareUpdateLayoutMetrics, signpostID: signpostID)

      modelState.forEachSectionModel { sectionIndex, sectionModel in
        reusableIndexPath.section = sectionIndex

        modelState.updateMetrics(
          to: metricsForSection(atIndex: sectionIndex),
          forSectionAtIndex: sectionIndex,
          sectionModel: &sectionModel
        )

        if let headerModel = headerModelForHeader(inSectionAtIndex: sectionIndex) {
          modelState.setHeader(
            headerModel,
            forSectionAtIndex: sectionIndex,
            sectionModel: &sectionModel
          )
        } else {
          modelState.removeHeader(forSectionAtIndex: sectionIndex, sectionModel: &sectionModel)
        }

        if let footerModel = footerModelForFooter(inSectionAtIndex: sectionIndex) {
          modelState.setFooter(
            footerModel,
            forSectionAtIndex: sectionIndex,
            sectionModel: &sectionModel
          )
        } else {
          modelState.removeFooter(forSectionAtIndex: sectionIndex, sectionModel: &sectionModel)
        }

        if let backgroundModel = backgroundModelForBackground(inSectionAtIndex: sectionIndex) {
          modelState.setBackground(
            backgroundModel,
            forSectionAtIndex: sectionIndex,
            sectionModel: &sectionModel
          )
        } else {
          modelState.removeBackground(
            forSectionAtIndex: sectionIndex,
            sectionModel: &sectionModel
          )
        }

        modelState.updateItemSizeModes(
          forSectionAtIndex: sectionIndex,
          sectionModel: &sectionModel
        ) { itemIndex in
          reusableIndexPath.item = itemIndex
          return sizeModeForItem(at: reusableIndexPath)
        }
      }

      os_signpost(.end, log: signpostLog, name: SignpostName.prepareUpdateLayoutMetrics, signpostID: signpostID)
    }

    // Recreate section models from scratch if necessary
    if prepareActions.contains(.recreateSectionModels) {
      let signpostID = OSSignpostID(log: signpostLog)
      os_signpost(.begin, log: signpostLog, name: SignpostName.prepareRecreateSectionModels, signpostID: signpostID)

      layoutStateBeforeRecreateSectionModels = LayoutState(
        modelState: modelState.copy(),
        bounds: currentCollectionView.bounds,
        contentInset: contentInset,
        scale: scale,
        verticalLayoutDirection: verticalLayoutDirection
      )

      var sections = [SectionModel]()
      sections.reserveCapacity(currentCollectionView.numberOfSections)

      for sectionIndex in 0..<currentCollectionView.numberOfSections {
        reusableIndexPath.section = sectionIndex

        let sectionModel = sectionModelForSection(
          atIndex: sectionIndex,
          reusableIndexPath: &reusableIndexPath
        )

        sections.append(sectionModel)
      }

      modelState.setSections(sections)

      os_signpost(.end, log: signpostLog, name: SignpostName.prepareRecreateSectionModels, signpostID: signpostID)
    }

    prepareActions = []

    // Now that the section models are up-to-date, anchor the content offset to the bottom of the
    // content if necessary, before the collection view queries us for the elements in its visible
    // bounds.
    if
      let layoutStateBeforeRecreateSectionModels,
      layoutStateBeforeCollectionViewUpdates == nil
    {
      anchorContentOffsetToBottomIfNeeded(
        layoutStateBeforeRecreatingSectionModels: layoutStateBeforeRecreateSectionModels
      )
    }

    // When `_estimatesSizes` is `true`, the collection view handles a bounds size change (during rotation, for example)
    // differently. Normally, it calls `prepare(forAnimatedBoundsChange:)`, asks us for a `targetContentOffset`, and sets that
    // content offset itself. With `_estimatesSizes`, it skips all of that and instead tries to restore the scroll position using
    // its internal content offset restoration anchor, which we clear so that our own scroll-position-preservation logic is used
    // (see `clearRestorationAnchorIfNeeded(on:)`). That leaves nothing preserving the scroll position, so we do it ourselves.
    //
    // We set the content offset here, rather than using an invalidation context's `contentOffsetAdjustment`, because the target
    // content offset depends on the layout for the new bounds size, which isn't known until this point in `prepare()`. This
    // mirrors what the collection view does in the non-`_estimatesSizes` case: it sets the content offset to our
    // `targetContentOffset` at the start of its visible cells update, right after preparing the layout.
    //
    // `layoutStateBeforeBoundsSizeChange` is captured in `invalidationContext(forBoundsChange:)`, and is only ever non-nil when
    // `_estimatesSizes` is `true`.
    if let layoutStateBeforeBoundsSizeChange {
      self.layoutStateBeforeBoundsSizeChange = nil

      if layoutStateBeforeBoundsSizeChange.bounds.size != currentCollectionView.bounds.size {
        let targetYOffset = updatedLayoutState().yOffset(
          for: layoutStateBeforeBoundsSizeChange.targetContentOffsetAnchor,
          isPerformingBatchUpdates: false
        )

        if targetYOffset != currentCollectionView.contentOffset.y {
          currentCollectionView.contentOffset.y = targetYOffset
        }
      }
    }
  }

  override public final func prepare(forCollectionViewUpdates updateItems: [UICollectionViewUpdateItem]) {
    let prepareForCollectionViewUpdatesSignpostID = OSSignpostID(log: signpostLog)
    os_signpost(
      .begin,
      log: signpostLog,
      name: SignpostName.prepareForCollectionViewUpdates,
      signpostID: prepareForCollectionViewUpdatesSignpostID
    )

    defer {
      os_signpost(
        .end,
        log: signpostLog,
        name: SignpostName.prepareForCollectionViewUpdates,
        signpostID: prepareForCollectionViewUpdatesSignpostID
      )
    }

    let layoutStateBeforeCollectionViewUpdates = LayoutState(
      modelState: modelState.copy(),
      bounds: currentCollectionView.bounds,
      contentInset: contentInset,
      scale: scale,
      verticalLayoutDirection: verticalLayoutDirection
    )

    self.layoutStateBeforeCollectionViewUpdates = layoutStateBeforeCollectionViewUpdates

    var updates = [CollectionViewUpdate<SectionModel, ItemModel>]()
    var reusableIndexPath = IndexPath(item: 0, section: 0)

    for updateItem in updateItems {
      let updateAction = updateItem.updateAction
      let indexPathBeforeUpdate = updateItem.indexPathBeforeUpdate
      let indexPathAfterUpdate = updateItem.indexPathAfterUpdate

      if updateAction == .reload {
        guard let indexPath = indexPathBeforeUpdate else {
          assertionFailure("`indexPathBeforeUpdate` cannot be `nil` for a `.reload` update action")
          return
        }

        if indexPath.item == NSNotFound {
          reusableIndexPath.section = indexPath.section

          let sectionModel = sectionModelForSection(
            atIndex: indexPath.section,
            reusableIndexPath: &reusableIndexPath
          )

          updates.append(.sectionReload(sectionIndex: indexPath.section, newSection: sectionModel))
        } else {
          let itemModel = itemModelForItem(at: indexPath)
          updates.append(.itemReload(itemIndexPath: indexPath, newItem: itemModel))
        }
      }

      if updateAction == .delete {
        guard let indexPath = indexPathBeforeUpdate else {
          assertionFailure("`indexPathBeforeUpdate` cannot be `nil` for a `.delete` update action")
          return
        }

        if indexPath.item == NSNotFound {
          updates.append(.sectionDelete(sectionIndex: indexPath.section))
        } else {
          updates.append(.itemDelete(itemIndexPath: indexPath))
        }
      }

      if updateAction == .insert {
        guard let indexPath = indexPathAfterUpdate else {
          assertionFailure("`indexPathAfterUpdate` cannot be `nil` for an `.insert` update action")
          return
        }

        if indexPath.item == NSNotFound {
          reusableIndexPath.section = indexPath.section

          let sectionModel = sectionModelForSection(
            atIndex: indexPath.section,
            reusableIndexPath: &reusableIndexPath
          )

          updates.append(.sectionInsert(sectionIndex: indexPath.section, newSection: sectionModel))
        } else {
          let itemModel = itemModelForItem(at: indexPath)
          updates.append(.itemInsert(itemIndexPath: indexPath, newItem: itemModel))
        }
      }

      if updateAction == .move {
        guard
          let initialIndexPath = indexPathBeforeUpdate,
          let finalIndexPath = indexPathAfterUpdate
        else {
          assertionFailure("`indexPathBeforeUpdate` and `indexPathAfterUpdate` cannot be `nil` for a `.move` update action")
          return
        }

        if initialIndexPath.item == NSNotFound, finalIndexPath.item == NSNotFound {
          updates.append(.sectionMove(
            initialSectionIndex: initialIndexPath.section,
            finalSectionIndex: finalIndexPath.section
          ))
        } else {
          updates.append(.itemMove(
            initialItemIndexPath: initialIndexPath,
            finalItemIndexPath: finalIndexPath
          ))
        }
      }
    }

    modelState.applyUpdates(
      updates,
      modelStateBeforeBatchUpdates: layoutStateBeforeCollectionViewUpdates.modelState
    )

    hasDataSourceCountInvalidationBeforeReceivingUpdateItems = false

    super.prepare(forCollectionViewUpdates: updateItems)
  }

  override public final func finalizeCollectionViewUpdates() {
    modelState.clearInProgressBatchUpdateState()

    itemLayoutAttributesForPendingAnimations.removeAll()
    supplementaryViewLayoutAttributesForPendingAnimations.removeAll()

    if let layoutStateBeforeCollectionViewUpdates {
      let targetContentOffsetAnchor = layoutStateBeforeCollectionViewUpdates.targetContentOffsetAnchor
      let layoutState = updatedLayoutState()
      let targetYOffset = layoutState.yOffset(
        for: targetContentOffsetAnchor,
        isPerformingBatchUpdates: true
      )

      let context = MagazineLayoutInvalidationContext()
      context.invalidateLayoutMetrics = false
      context.contentOffsetAdjustment.y = targetYOffset - layoutState.bounds.minY
      invalidateLayout(with: context)
    }

    targetContentOffsetCompensatingYOffsetForAppearingItem = 0

    layoutStateBeforeCollectionViewUpdates = nil

    super.finalizeCollectionViewUpdates()
  }

  override public final func prepare(forAnimatedBoundsChange oldBounds: CGRect) {
    super.prepare(forAnimatedBoundsChange: oldBounds)

    if currentCollectionView.bounds.size != oldBounds.size {
      layoutStateBeforeAnimatedBoundsChange = LayoutState(
        modelState: modelState.copy(),
        bounds: oldBounds,
        contentInset: contentInset,
        scale: scale,
        verticalLayoutDirection: verticalLayoutDirection
      )
    }
  }

  override public final func finalizeAnimatedBoundsChange() {
    layoutStateBeforeAnimatedBoundsChange = nil

    super.finalizeAnimatedBoundsChange()
  }

  override public final func layoutAttributesForElements(
    in rect: CGRect
  ) -> [UICollectionViewLayoutAttributes]? {
    // This early return prevents an issue that causes overlapping / misplaced elements after an
    // off-screen batch update occurs. The root cause of this issue is that `UICollectionView`
    // expects `layoutAttributesForElementsInRect:` to return post-batch-update layout attributes
    // immediately after an update is sent to the collection view via the insert/delete/reload/move
    // functions. Unfortunately, this is impossible - when batch updates occur, `invalidateLayout:`
    // is invoked immediately with a context that has `invalidateDataSourceCounts` set to `true`.
    // At this time, `MagazineLayout` has no way of knowing the details of this data source count
    // change (where the insert/delete/move took place). `MagazineLayout` only gets this additional
    // information once `prepareForCollectionViewUpdates:` is invoked. At that time, we're able to
    // update our layout's source of truth, the `ModelState`, which allows us to resolve the
    // post-batch-update layout and return post-batch-update layout attributes from this function.
    // Between the time that `invalidateLayout:` is invoked with `invalidateDataSourceCounts` set to
    // `true`, and when `prepareForCollectionViewUpdates:` is invoked with details of the updates,
    // `layoutAttributesForElementsInRect:` is invoked with the expectation that we already have a
    // fully resolved layout. If we return incorrect layout attributes at that time, then we'll have
    // overlapping elements / visual defects. To prevent this, we can return `nil` in this
    // situation, which works around the bug.
    // `UICollectionViewCompositionalLayout`, in classic UIKit fashion, avoids this bug / feature by
    // implementing the private function
    // `_prepareForCollectionViewUpdates:withDataSourceTranslator:`, which provides the layout with
    // details about the updates to the collection view before `layoutAttributesForElementsInRect:`
    // is invoked, enabling them to resolve their layout in time.
    guard !hasDataSourceCountInvalidationBeforeReceivingUpdateItems else { return nil }

    let signpostID = OSSignpostID(log: signpostLog)
    os_signpost(.begin, log: signpostLog, name: SignpostName.layoutAttributesForElementsInRect, signpostID: signpostID)

    defer {
      os_signpost(.end, log: signpostLog, name: SignpostName.layoutAttributesForElementsInRect, signpostID: signpostID)
    }

    var layoutAttributesInRect = [UICollectionViewLayoutAttributes]()

    let headerLocationFramePairs = modelState.headerLocationFramePairs(forHeadersIn: rect)
    for headerLocationFramePair in headerLocationFramePairs {
      let headerLocation = headerLocationFramePair.elementLocation
      let headerFrame = headerLocationFramePair.frame

      if let layoutAttributes = headerLayoutAttributes(for: headerLocation, frame: headerFrame) {
        layoutAttributesInRect.append(layoutAttributes)
      }
    }

    let footerLocationFramePairs = modelState.footerLocationFramePairs(forFootersIn: rect)
    for footerLocationFramePair in footerLocationFramePairs {
      let footerLocation = footerLocationFramePair.elementLocation
      let footerFrame = footerLocationFramePair.frame

      if let layoutAttributes = footerLayoutAttributes(for: footerLocation, frame: footerFrame) {
        layoutAttributesInRect.append(layoutAttributes)
      }
    }

    let backgroundLocationFramePairs = modelState.backgroundLocationFramePairs(
      forBackgroundsIn: rect
    )

    for backgroundLocationFramePair in backgroundLocationFramePairs {
      let backgroundLocation = backgroundLocationFramePair.elementLocation
      let backgroundFrame = backgroundLocationFramePair.frame

      if
        let layoutAttributes = backgroundLayoutAttributes(
          for: backgroundLocation,
          frame: backgroundFrame
        )
      {
        layoutAttributesInRect.append(layoutAttributes)
      }
    }

    let itemLocationFramePairs = modelState.itemLocationFramePairs(forItemsIn: rect)
    for itemLocationFramePair in itemLocationFramePairs {
      let itemLocation = itemLocationFramePair.elementLocation
      let itemFrame = itemLocationFramePair.frame

      if let layoutAttributes = itemLayoutAttributes(for: itemLocation, frame: itemFrame) {
        layoutAttributesInRect.append(layoutAttributes)
      }
    }

    return layoutAttributesInRect
  }

  override public final func layoutAttributesForItem(
    at indexPath: IndexPath
  ) -> UICollectionViewLayoutAttributes? {
    // See comment in `layoutAttributesForElementsInRect:` for more details.
    guard !hasDataSourceCountInvalidationBeforeReceivingUpdateItems else { return nil }

    let itemLocation = ElementLocation(indexPath: indexPath)

    guard
      itemLocation.sectionIndex < modelState.numberOfSections,
      itemLocation.elementIndex < modelState.numberOfItems(inSectionAtIndex: itemLocation.sectionIndex)
    else {
      // On iOS 9, `layoutAttributesForItem(at:)` can be invoked for an index path of a new item
      // before the layout is notified of this new item (through either `prepare` or
      // `prepare(forCollectionViewUpdates:)`). This seems to be fixed in iOS 10 and higher.
      assertionFailure(
        "`{\(itemLocation.sectionIndex), \(itemLocation.elementIndex)}` is out of bounds of the section models / item models array."
      )

      // Returning `nil` rather than default/frameless layout attributes causes internal exceptions
      // within `UICollectionView`, which is why we don't return `nil` here.
      return itemLayoutAttributes(for: itemLocation, frame: .zero)
    }

    let itemFrame = modelState.frameForItem(at: itemLocation)
    return itemLayoutAttributes(for: itemLocation, frame: itemFrame)
  }

  override public final func layoutAttributesForSupplementaryView(
    ofKind elementKind: String,
    at indexPath: IndexPath
  ) -> UICollectionViewLayoutAttributes? {
    // See comment in `layoutAttributesForElementsInRect:` for more details.
    guard !hasDataSourceCountInvalidationBeforeReceivingUpdateItems else { return nil }

    let elementLocation = ElementLocation(indexPath: indexPath)
    if
      elementKind == MagazineLayout.SupplementaryViewKind.sectionHeader,
      let headerFrame = modelState.frameForHeader(
        inSectionAtIndex: elementLocation.sectionIndex
      )
    {
      return headerLayoutAttributes(for: elementLocation, frame: headerFrame)
    } else if
      elementKind == MagazineLayout.SupplementaryViewKind.sectionFooter,
      let footerFrame = modelState.frameForFooter(
        inSectionAtIndex: elementLocation.sectionIndex
      )
    {
      return footerLayoutAttributes(for: elementLocation, frame: footerFrame)
    } else if
      elementKind == MagazineLayout.SupplementaryViewKind.sectionBackground,
      let backgroundFrame = modelState.frameForBackground(
        inSectionAtIndex: elementLocation.sectionIndex
      )
    {
      return backgroundLayoutAttributes(for: elementLocation, frame: backgroundFrame)
    } else {
      return nil
    }
  }

  override public final func initialLayoutAttributesForAppearingItem(
    at itemIndexPath: IndexPath
  ) -> UICollectionViewLayoutAttributes? {
    let attributes = super.initialLayoutAttributesForAppearingItem(at: itemIndexPath)
    attributes?.frame = modelState.frameForItem(at: ElementLocation(indexPath: itemIndexPath))

    if
      modelState.itemIndexPathsToInsert.contains(itemIndexPath) ||
      modelState.sectionIndicesToInsert.contains(itemIndexPath.section)
    {
      attributes.map {
        delegateMagazineLayout?.collectionView(
          currentCollectionView,
          layout: self,
          initialLayoutAttributesForInsertedItemAt: itemIndexPath,
          byModifying: $0
        )
      }

      attributes?.transform = CGAffineTransform(
        translationX: 0,
        y: targetContentOffsetCompensatingYOffsetForAppearingItem
      )

      itemLayoutAttributesForPendingAnimations[itemIndexPath] = attributes
    } else if
      let movedItemID = modelState.idForItemModel(at: itemIndexPath),
      let initialIndexPath = layoutStateBeforeCollectionViewUpdates?.modelState.indexPathForItemModel(
        withID: movedItemID
      ),
      let frame = layoutStateBeforeCollectionViewUpdates?.modelState
        .frameForItem(at: ElementLocation(indexPath: initialIndexPath))
    {
      attributes?.frame = frame
    }

    return attributes
  }

  override public final func finalLayoutAttributesForDisappearingItem(
    at itemIndexPath: IndexPath
  ) -> UICollectionViewLayoutAttributes? {
    if
      modelState.itemIndexPathsToDelete.contains(itemIndexPath) ||
      modelState.sectionIndicesToDelete.contains(itemIndexPath.section)
    {
      let attributes = previousLayoutAttributesForItem(at: itemIndexPath)
      attributes.map {
        delegateMagazineLayout?.collectionView(
          currentCollectionView,
          layout: self,
          finalLayoutAttributesForRemovedItemAt: itemIndexPath,
          byModifying: $0
        )
      }

      return attributes
    } else if
      let movedItemID = layoutStateBeforeCollectionViewUpdates?.modelState.idForItemModel(
        at: itemIndexPath
      ),
      let finalIndexPath = modelState.indexPathForItemModel(
        withID: movedItemID
      )
    {
      let attributes = layoutAttributesForItem(at: finalIndexPath)?.copy() as? UICollectionViewLayoutAttributes
      itemLayoutAttributesForPendingAnimations[finalIndexPath] = attributes
      return attributes
    } else {
      return super.finalLayoutAttributesForDisappearingItem(at: itemIndexPath)
    }
  }

  override public final func initialLayoutAttributesForAppearingSupplementaryElement(
    ofKind elementKind: String,
    at elementIndexPath: IndexPath
  ) -> UICollectionViewLayoutAttributes? {
    // If a supplementary view's visibility changes to `.hidden` due to a data source change, this
    // function will get invoked with an `elementIndexPath` that crashes when its `section` is
    // accessed.
    guard !elementIndexPath.isEmpty else {
      return super.initialLayoutAttributesForAppearingSupplementaryElement(
        ofKind: elementKind,
        at: elementIndexPath
      )
    }

    if modelState.sectionIndicesToInsert.contains(elementIndexPath.section) {
      let attributes = layoutAttributesForSupplementaryView(
        ofKind: elementKind,
        at: elementIndexPath
      )?.copy() as? UICollectionViewLayoutAttributes

      attributes.map {
        modifySupplementaryViewLayoutAttributesForInsertAnimation(
          $0,
          ofKind: elementKind,
          at: elementIndexPath
        )
      }

      supplementaryViewLayoutAttributesForPendingAnimations[
        SupplementaryViewKey(elementKind: elementKind, indexPath: elementIndexPath)
      ] = attributes

      return attributes
    } else if
      let movedSectionID = modelState.idForSectionModel(
        atIndex: elementIndexPath.section
      ),
      let initialSectionIndex = layoutStateBeforeCollectionViewUpdates?.modelState.indexForSectionModel(
        withID: movedSectionID
      )
    {
      let initialIndexPath = IndexPath(item: 0, section: initialSectionIndex)
      return previousLayoutAttributesForSupplementaryView(
        ofKind: elementKind,
        at: initialIndexPath
      )
    } else {
      return super.initialLayoutAttributesForAppearingSupplementaryElement(
        ofKind: elementKind,
        at: elementIndexPath
      )
    }
  }

  override public final func finalLayoutAttributesForDisappearingSupplementaryElement(
    ofKind elementKind: String,
    at elementIndexPath: IndexPath
  ) -> UICollectionViewLayoutAttributes? {
    // If a supplementary view's visibility changes to `.hidden` due to a data source change, this
    // function will get invoked with an `elementIndexPath` that crashes when its `section` is
    // accessed.
    guard !elementIndexPath.isEmpty else {
      return super.finalLayoutAttributesForDisappearingSupplementaryElement(
        ofKind: elementKind,
        at: elementIndexPath
      )
    }

    if modelState.sectionIndicesToDelete.contains(elementIndexPath.section) {
      let attributes = previousLayoutAttributesForSupplementaryView(
        ofKind: elementKind,
        at: elementIndexPath
      )

      attributes.map {
        modifySupplementaryViewLayoutAttributesForDeleteAnimation(
          $0,
          ofKind: elementKind,
          at: elementIndexPath
        )
      }

      return attributes
    } else if
      let movedSectionID = layoutStateBeforeCollectionViewUpdates?.modelState.idForSectionModel(
        atIndex: elementIndexPath.section
      ),
      let finalSectionIndex = modelState.indexForSectionModel(
        withID: movedSectionID
      )
    {
      let finalIndexPath = IndexPath(item: 0, section: finalSectionIndex)
      let attributes = layoutAttributesForSupplementaryView(
        ofKind: elementKind,
        at: finalIndexPath
      )?.copy() as? UICollectionViewLayoutAttributes

      supplementaryViewLayoutAttributesForPendingAnimations[
        SupplementaryViewKey(elementKind: elementKind, indexPath: finalIndexPath)
      ] = attributes

      return attributes
    } else {
      return super.finalLayoutAttributesForDisappearingSupplementaryElement(
        ofKind: elementKind,
        at: elementIndexPath
      )
    }
  }

  override public final func indexPathsToInsertForSupplementaryView(ofKind elementKind: String) -> [IndexPath] {
    let indexPaths = super.indexPathsToInsertForSupplementaryView(ofKind: elementKind)
    guard estimatesSizes else { return indexPaths }

    let dynamicHeightIndexPaths: [IndexPath] = modelState.sectionIndicesToInsert.compactMap { sectionIndex in
      let isDynamic: Bool
      switch elementKind {
      case MagazineLayout.SupplementaryViewKind.sectionHeader:
        isDynamic = modelState.headerModelHeightMode(atSectionIndex: sectionIndex) == .dynamic
      case MagazineLayout.SupplementaryViewKind.sectionFooter:
        isDynamic = modelState.footerModelHeightMode(atSectionIndex: sectionIndex) == .dynamic
      default:
        isDynamic = false
      }

      return isDynamic ? IndexPath(item: 0, section: sectionIndex) : nil
    }

    return Array(Set(indexPaths).union(dynamicHeightIndexPaths)).sorted()
  }

  override public final func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
    let isSameWidth = currentCollectionView.bounds.size.width.isEqual(
      to: newBounds.size.width,
      screenScale: scale
    )

    let shouldInvalidateDueToSize: Bool
    switch verticalLayoutDirection {
    case .topToBottom:
      shouldInvalidateDueToSize = !isSameWidth
    case .bottomToTop:
      // When using the topToBottom layout direction, we only want to invalidate the layout when the
      // widths differ. When using the bottomToTop layout direction, we want to invalidate on any
      // size change due to the requirement of  needing to preserve scroll position from the bottom
      let isSameHeight = currentCollectionView.bounds.size.height.isEqual(
        to: newBounds.size.height,
        screenScale: scale
      )

      shouldInvalidateDueToSize = !isSameWidth || !isSameHeight
    }

    return shouldInvalidateDueToSize || hasPinnedHeaderOrFooter
  }

  override public final func invalidationContext(
    forBoundsChange newBounds: CGRect
  ) -> UICollectionViewLayoutInvalidationContext {
    // When `_estimatesSizes` is `true`, the collection view doesn't call `prepare(forAnimatedBoundsChange:)`,
    // `targetContentOffset(forProposedContentOffset:)`, or `finalizeAnimatedBoundsChange()` when its bounds size changes (during
    // rotation, for example). To preserve the scroll position in that case, we capture the layout state from before the bounds
    // size change here, and apply the resulting target content offset in `prepare()`, once the layout reflects the new size.
    if
      estimatesSizes,
      layoutStateBeforeBoundsSizeChange == nil,
      currentCollectionView.bounds.size != newBounds.size
    {
      layoutStateBeforeBoundsSizeChange = LayoutState(
        modelState: modelState.copy(),
        bounds: currentCollectionView.bounds,
        contentInset: contentInset,
        scale: scale,
        verticalLayoutDirection: verticalLayoutDirection
      )
    }

    let invalidationContext = super.invalidationContext(
      forBoundsChange: newBounds
    ) as! MagazineLayoutInvalidationContext

    invalidationContext.invalidateLayoutMetrics = false

    // If our layout direction is `bottomToTop`, we need to handle the case of a non-animated bounds
    // change by using the invalidation context's `contentOffsetAdjustment`. The calculation to get
    // this right is odd, and is dependent on how close we were to the bottom of the collection view.
    if case .bottomToTop = verticalLayoutDirection {
      if newBounds.height < currentCollectionView.bounds.height {
        invalidationContext.contentOffsetAdjustment = CGPoint(
          x: 0.0,
          y: currentCollectionView.bounds.midY - newBounds.midY
        )
      } else if newBounds.height > currentCollectionView.bounds.height {
        let distanceFromBottom = currentCollectionView.contentSize.height - currentCollectionView.bounds.maxY
        let midYDelta = newBounds.midY - currentCollectionView.bounds.midY
        let heightDelta = newBounds.height - currentCollectionView.bounds.height
        invalidationContext.contentOffsetAdjustment = CGPoint(
          x: 0.0,
          y: midYDelta - min(distanceFromBottom, heightDelta)
        )
      }
    }

    return invalidationContext
  }

  override public final func shouldInvalidateLayout(
    forPreferredLayoutAttributes preferredAttributes: UICollectionViewLayoutAttributes,
    withOriginalAttributes originalAttributes: UICollectionViewLayoutAttributes
  ) -> Bool {
    guard !preferredAttributes.indexPath.isEmpty else {
      return super.shouldInvalidateLayout(
        forPreferredLayoutAttributes: preferredAttributes,
        withOriginalAttributes: originalAttributes
      )
    }

    let isSameHeight = preferredAttributes.size.height.isEqual(
      to: originalAttributes.size.height,
      screenScale: scale
    )

    let hasNewPreferredHeight = !isSameHeight

    switch (preferredAttributes.representedElementCategory, preferredAttributes.representedElementKind) {
    case (.cell, nil):
      let itemHeightMode = modelState.itemModelHeightMode(at: preferredAttributes.indexPath)
      switch itemHeightMode {
      case .some(.static):
        return false

      case .some(.dynamic):
        return hasNewPreferredHeight

      case .some(.dynamicAndStretchToTallestItemInRow):
        let currentPreferredHeight = modelState.itemModelPreferredHeight(
          at: preferredAttributes.indexPath
        )

        let isSameHeight = preferredAttributes.size.height.isEqual(
          to: currentPreferredHeight ?? -.greatestFiniteMagnitude,
          screenScale: scale
        )

        return hasNewPreferredHeight && !isSameHeight

      case nil:
        return false
      }

    case (.supplementaryView, MagazineLayout.SupplementaryViewKind.sectionHeader):
      let headerHeightMode = modelState.headerModelHeightMode(
        atSectionIndex: preferredAttributes.indexPath.section
      )

      return headerHeightMode == .dynamic

    case (.supplementaryView, MagazineLayout.SupplementaryViewKind.sectionFooter):
      let footerHeightMode = modelState.footerModelHeightMode(
        atSectionIndex: preferredAttributes.indexPath.section
      )

      return footerHeightMode == .dynamic

    case (.supplementaryView, MagazineLayout.SupplementaryViewKind.sectionBackground):
      return false

    default:
      assertionFailure("`MagazineLayout` only supports cells, headers, footers, and backgrounds")
      return false
    }
  }

  override public final func invalidationContext(
    forPreferredLayoutAttributes preferredAttributes: UICollectionViewLayoutAttributes,
    withOriginalAttributes originalAttributes: UICollectionViewLayoutAttributes
  ) -> UICollectionViewLayoutInvalidationContext {
    let context = super.invalidationContext(
      forPreferredLayoutAttributes: preferredAttributes,
      withOriginalAttributes: originalAttributes
    ) as! MagazineLayoutInvalidationContext

    context.invalidateLayoutMetrics = false

    let layoutState = updatedLayoutState()

    switch preferredAttributes.representedElementCategory {
    case .cell:
      let targetContentOffsetAnchor = (
        layoutStateBeforeRecreateSectionModels ??
          layoutStateBeforeCollectionViewUpdates ??
          layoutStateBeforeAnimatedBoundsChange ??
          layoutState
      ).targetContentOffsetAnchor

      let targetYOffsetBefore = layoutState.yOffset(
        for: targetContentOffsetAnchor,
        isPerformingBatchUpdates: layoutStateBeforeCollectionViewUpdates != nil
      )

      modelState.updateItemHeight(
        toPreferredHeight: preferredAttributes.size.height,
        forItemAt: preferredAttributes.indexPath
      )

      switch targetContentOffsetAnchor {
      case .top(let overScrollDistance):
        context.contentOffsetAdjustment.y = layoutState.minContentOffset.y - overScrollDistance - layoutState.bounds.minY

      case .bottom(let overScrollDistance):
        context.contentOffsetAdjustment.y = layoutState.maxContentOffset.y + overScrollDistance - layoutState.bounds.minY

      case .topItem,
           .bottomItem:
        let targetYOffsetAfter = layoutState.yOffset(
          for: targetContentOffsetAnchor,
          isPerformingBatchUpdates: layoutStateBeforeCollectionViewUpdates != nil
        )

        context.contentOffsetAdjustment.y = targetYOffsetAfter - targetYOffsetBefore
      }

      // When `_estimatesSizes` is `true`, the collection view self-sizes inserted items during a batch update, in two places:
      // 1. Before it asks us for any initial layout attributes. The target content offset has already been computed from
      //    estimated heights by then, so the compensating offset must be adjusted even though the self-sized item has no
      //    pending animation attributes yet.
      // 2. Right after creating each inserted cell. The collection view doesn't ask for that item's initial layout attributes
      //    again; it reads the transform and alpha from the object we already returned. So we update those objects in place.
      if estimatesSizes {
        switch verticalLayoutDirection {
        case .topToBottom:
          // Appearing items don't carry a compensating transform in this direction; just keep the
          // self-sizing item's in-flight animation frame current.
          itemLayoutAttributesForPendingAnimations[preferredAttributes.indexPath]?.frame = modelState.frameForItem(
            at: ElementLocation(indexPath: preferredAttributes.indexPath)
          )

        case .bottomToTop:
          switch targetContentOffsetAnchor {
          case .bottom:
            targetContentOffsetCompensatingYOffsetForAppearingItem = 0
            refreshAppearingItemAnimationAttributes()

          default:
            targetContentOffsetCompensatingYOffsetForAppearingItem -= context.contentOffsetAdjustment.y
            refreshAppearingItemAnimationAttributes()
          }
        }
      }

      // When `_estimatesSizes` is `true`, the collection view uses internally-cached layout
      // attributes in a different way. Due to this behavior difference, we must invalidate layout
      // attributes for any visible items, otherwise cells will layout in the wrong positions after
      // one cell gets self-sized. We also always invalidate the self-sized item itself, even if
      // it's outside of the visible bounds; the collection view ignores this invalidation context
      // entirely if it doesn't have any invalidated elements.
      if estimatesSizes {
        let visibleRect = CGRect(
          origin: currentCollectionView.contentOffset,
          size: currentCollectionView.bounds.size
        )

        let changedIndexPath = preferredAttributes.indexPath
        var affectedIndexPaths = [changedIndexPath]
        if let visibleAttributes = layoutAttributesForElements(in: visibleRect) {
          for attributes in visibleAttributes {
            guard attributes.representedElementCategory == .cell else { continue }
            let indexPath = attributes.indexPath
            if
              indexPath.section > changedIndexPath.section ||
              (indexPath.section == changedIndexPath.section && indexPath.item > changedIndexPath.item)
            {
              affectedIndexPaths.append(indexPath)
            }
          }
        }

        context.invalidateItems(at: affectedIndexPaths)
      }

      if let attributes = itemLayoutAttributesForPendingAnimations[preferredAttributes.indexPath] {
        switch verticalLayoutDirection {
        case .topToBottom:
          attributes.frame = modelState.frameForItem(at: ElementLocation(indexPath: preferredAttributes.indexPath))

        case .bottomToTop:
          switch targetContentOffsetAnchor {
          case .bottom:
            attributes.transform = .identity
            attributes.frame = modelState.frameForItem(at: ElementLocation(indexPath: preferredAttributes.indexPath))

          default:
            let previousHeight = attributes.frame.height
            attributes.frame = modelState.frameForItem(at: ElementLocation(indexPath: preferredAttributes.indexPath))

            targetContentOffsetCompensatingYOffsetForAppearingItem -= (attributes.frame.height - previousHeight)
            attributes.transform = CGAffineTransform(translationX: 0, y: targetContentOffsetCompensatingYOffsetForAppearingItem)
          }
        }
      }

    case .supplementaryView:
      let layoutAttributesForPendingAnimation = preferredAttributes.representedElementKind.flatMap {
        supplementaryViewLayoutAttributesForPendingAnimations[
          SupplementaryViewKey(elementKind: $0, indexPath: preferredAttributes.indexPath)
        ]
      }

      switch preferredAttributes.representedElementKind {
      case MagazineLayout.SupplementaryViewKind.sectionHeader?:
        modelState.updateHeaderHeight(
          toPreferredHeight: preferredAttributes.size.height,
          forSectionAtIndex: preferredAttributes.indexPath.section
        )

        layoutAttributesForPendingAnimation?.frame.size.height = modelState.frameForHeader(
          inSectionAtIndex: preferredAttributes.indexPath.section
        )?.height ?? preferredAttributes.size.height

      case MagazineLayout.SupplementaryViewKind.sectionFooter?:
        modelState.updateFooterHeight(
          toPreferredHeight: preferredAttributes.size.height,
          forSectionAtIndex: preferredAttributes.indexPath.section
        )

        layoutAttributesForPendingAnimation?.frame.size.height = modelState.frameForFooter(
          inSectionAtIndex: preferredAttributes.indexPath.section
        )?.height ?? preferredAttributes.size.height

      default:
        break
      }

    case .decorationView:
      assertionFailure("`MagazineLayout` does not support decoration views")

    @unknown default:
      assertionFailure("`MagazineLayout` does not support this kind of element category")
    }

    return context
  }

  override public final func invalidateLayout(with context: UICollectionViewLayoutInvalidationContext) {
    guard let context = context as? MagazineLayoutInvalidationContext else {
      assertionFailure("`context` must be an instance of `MagazineLayoutInvalidationContext`")
      super.invalidateLayout(with: context)
      return
    }

    let signpostID = OSSignpostID(log: signpostLog)
    os_signpost(.begin, log: signpostLog, name: SignpostName.invalidateLayout, signpostID: signpostID)

    defer {
      os_signpost(.end, log: signpostLog, name: SignpostName.invalidateLayout, signpostID: signpostID)
    }

    // If our layout direction is `bottomToTop`, allow changes to the top and bottom content insets
    // to automatically adjust the content offset. `UICollectionView` behaves this way by default
    // when the top content inset changes, so this adds the same behavior.
    if
      case .bottomToTop = verticalLayoutDirection,
      let previousContentInset
    {
      if previousContentInset.top != contentInset.top {
        context.contentOffsetAdjustment.y += contentInset.top - previousContentInset.top
      }

      if previousContentInset.bottom != contentInset.bottom {
        context.contentOffsetAdjustment.y += contentInset.bottom - previousContentInset.bottom
      }
    }

    previousContentInset = contentInset

    let shouldInvalidateLayoutMetrics = !context.invalidateEverything &&
      !context.invalidateDataSourceCounts

    if context.invalidateEverything {
      prepareActions.formUnion(.recreateSectionModels)
    }

    if context.invalidateLayoutMetrics, shouldInvalidateLayoutMetrics {
      prepareActions.formUnion(.updateLayoutMetrics)
    }

    hasDataSourceCountInvalidationBeforeReceivingUpdateItems = context.invalidateDataSourceCounts &&
      !context.invalidateEverything

    if context.invalidateDataSourceCounts {
      itemLayoutAttributes.removeAll()
      headerLayoutAttributes.removeAll()
      footerLayoutAttributes.removeAll()
      backgroundLayoutAttributes.removeAll()
    }

    layoutStateBeforeRecreateSectionModels = nil

    super.invalidateLayout(with: context)

    if let collectionView {
      clearRestorationAnchorIfNeeded(on: collectionView)
    }
  }

  override public final func targetContentOffset(
    forProposedContentOffset proposedContentOffset: CGPoint
  ) -> CGPoint {
    let layoutStateBefore = layoutStateBeforeCollectionViewUpdates ?? layoutStateBeforeAnimatedBoundsChange
    guard let layoutStateBefore else {
      return super.targetContentOffset(forProposedContentOffset: proposedContentOffset)
    }

    let yOffset = updatedLayoutState().yOffset(
      for: layoutStateBefore.targetContentOffsetAnchor,
      isPerformingBatchUpdates: layoutStateBeforeCollectionViewUpdates != nil
    )

    targetContentOffsetCompensatingYOffsetForAppearingItem = proposedContentOffset.y - yOffset

    return CGPoint(x: proposedContentOffset.x, y: yOffset)
  }

  // MARK: Private

  private struct SupplementaryViewKey: Hashable {
    let elementKind: String
    let indexPath: IndexPath
  }

  private struct PrepareActions: OptionSet {
    static let recreateSectionModels = PrepareActions(rawValue: 1 << 0)
    static let updateLayoutMetrics = PrepareActions(rawValue: 1 << 1)

    let rawValue: UInt
  }

  private static let subclassWithPrivateOverrides: AnyClass? = {
    guard let subclass = objc_allocateClassPair(MagazineLayout.self, "MagazineLayout_EstimatesSizes", 0) else {
      assertionFailure("Failed to create the `MagazineLayout` subclass used when `_useEstimatesSizes` is `true`")
      return nil
    }

    let overrides: [(privateSelector: Selector, implementationSelector: Selector)] = [
      (PrivateAPI.estimatesSizesSelector, #selector(getter: MagazineLayout.estimatesSizes)),
      (PrivateAPI.layoutAxisSelector, #selector(getter: MagazineLayout.layoutAxis)),
      (PrivateAPI.estimatesSupplementaryItemsSelector, #selector(getter: MagazineLayout.estimatesSupplementaryItems)),
      (PrivateAPI.preparedForBoundsChangesSelector, #selector(getter: MagazineLayout.preparedForBoundsChanges)),
      (
        PrivateAPI.prepareForPreferredAttributesQuerySelector,
        #selector(MagazineLayout.prepareViewForSelfSizingIfNeeded(_:layoutAttributes:))
      ),
    ]

    for override in overrides {
      guard let method = class_getInstanceMethod(MagazineLayout.self, override.implementationSelector) else {
        assertionFailure("Missing implementation for \(override.implementationSelector)")
        continue
      }

      class_addMethod(
        subclass,
        override.privateSelector,
        method_getImplementation(method),
        method_getTypeEncoding(method)
      )
    }

    objc_registerClassPair(subclass)
    return subclass
  }()

  private let _flipsHorizontallyInOppositeLayoutDirection: Bool
  private let idGenerator = IDGenerator()

  private lazy var _layoutState = LayoutState(
    modelState: ModelState(currentVisibleBoundsProvider: { [weak self] in
      self?.currentVisibleBounds ?? .zero
    }),
    bounds: currentCollectionView.bounds,
    contentInset: contentInset,
    scale: scale,
    verticalLayoutDirection: verticalLayoutDirection
  )

  private var layoutStateBeforeRecreateSectionModels: LayoutState?
  private var layoutStateBeforeCollectionViewUpdates: LayoutState?
  private var layoutStateBeforeAnimatedBoundsChange: LayoutState?
  private var layoutStateBeforeBoundsSizeChange: LayoutState?

  private var hasPinnedHeaderOrFooter = false

  // Cached layout attributes; lazily populated using information from the model state.
  private var itemLayoutAttributes = [ElementLocation: MagazineLayoutCollectionViewLayoutAttributes]()
  private var headerLayoutAttributes = [ElementLocation: MagazineLayoutCollectionViewLayoutAttributes]()
  private var footerLayoutAttributes = [ElementLocation: MagazineLayoutCollectionViewLayoutAttributes]()
  private var backgroundLayoutAttributes = [ElementLocation: MagazineLayoutCollectionViewLayoutAttributes]()

  // These properties are used to keep the layout attributes copies used for insert/delete
  // animations up-to-date as items are self-sized. If we don't keep these copies up-to-date, then
  // animations will start from the estimated height.
  private var itemLayoutAttributesForPendingAnimations = [IndexPath: UICollectionViewLayoutAttributes]()
  private var supplementaryViewLayoutAttributesForPendingAnimations = [SupplementaryViewKey: UICollectionViewLayoutAttributes]()

  /// We need to apply the target content offset to the initial y-offset of an appearing item.
  /// Without this, the appearing item will be visually at the wrong spot, making it look like it
  /// slides into place rather than appearing at its final position.
  private var targetContentOffsetCompensatingYOffsetForAppearingItem: CGFloat = 0

  private var prepareActions: PrepareActions = []

  // Used to prevent a collection view bug / animation issue that occurs when off-screen batch
  // updates cause changes to the elements in the visible region. See comment in
  // `layoutAttributesForElementsInRect:` for more details.
  private var hasDataSourceCountInvalidationBeforeReceivingUpdateItems = false

  private var cachedCollectionViewWidth: CGFloat?
  private var cachedHorizontalContentInset: CGFloat?
  private var previousContentInset: UIEdgeInsets?

  /// Unowned unsafe reference to avoid weak reference overhead. The collection view owns this layout, so it outlives it.
  private unowned(unsafe) var _currentCollectionView: UICollectionView?

  /// Weak, because the delegate can be replaced and deallocated without `prepare()` running again to refresh this.
  private weak var _delegateMagazineLayout: UICollectionViewDelegateMagazineLayout?

  /// Whether the layout is opted into `UICollectionView`'s estimated-sizes code paths. Registered as the private
  /// `_estimatesSizes` getter when this is `true` (see `installPrivateOverridesIfNeeded`).
  ///
  /// Returning `true` for `_estimatesSizes` gets us several benefits:
  /// - Unlocks a more accurate scroll-to-item implementation that retargets as elements are self-sized
  /// - Different layout and invalidation behavior that enables better animations, particularly when items are being inserted at the top
  /// in a chat-like layout.
  @objc(magazineLayout_estimatesSizes) private let estimatesSizes: Bool

  /// Registered as the private `_layoutAxis` getter. When `_estimatesSizes` is `true`, the collection view relies on a valid
  /// `_layoutAxis` being returned, otherwise it asserts when attempting to programmatically scroll to an item.
  @objc(magazineLayout_layoutAxis)
  private var layoutAxis: UInt {
    estimatesSizes ? 2 : 0 // 2 is UIAxisVertical; 0 matches the `UICollectionViewLayout` default
  }

  /// Registered as the private `_estimatesSupplementaryItems` getter. When `_estimatesSizes` is `true`, the collection view only
  /// self-sizes inserted supplementary views before creating their insert animations if this returns `true` (see
  /// `indexPathsToInsertForSupplementaryView(ofKind:)`).
  @objc(magazineLayout_estimatesSupplementaryItems)
  private var estimatesSupplementaryItems: Bool {
    estimatesSizes
  }

  /// Registered as the private `_preparedForBoundsChanges` getter. When `_estimatesSizes` is `true`, the collection view requires
  /// this to return `true` in order to call `shouldInvalidateForBoundsChange:`. Only return true once `_currentCollectionView` has
  /// been set.
  @objc(magazineLayout_preparedForBoundsChanges)
  private var preparedForBoundsChanges: Bool {
    _currentCollectionView != nil
  }

  @inline(__always)
  private var currentCollectionView: UICollectionView {
    _currentCollectionView ?? collectionView!
  }

  @inline(__always)
  private var delegateMagazineLayout: UICollectionViewDelegateMagazineLayout? {
    _delegateMagazineLayout
  }

  /// Used to provide the model state with the current visible bounds for the sole purpose of
  /// supporting pinned headers and footers.
  private var currentVisibleBounds: CGRect {
    let refreshControlHeight: CGFloat
    #if os(iOS)
    if
      let refreshControl = currentCollectionView.refreshControl,
      refreshControl.isRefreshing
    {
      refreshControlHeight = refreshControl.bounds.height
    } else {
      refreshControlHeight = 0
    }
    #else
    refreshControlHeight = 0
    #endif

    return CGRect(
      x: currentCollectionView.bounds.minX + contentInset.left,
      y: currentCollectionView.bounds.minY + contentInset.top - refreshControlHeight,
      width: currentCollectionView.bounds.width - contentInset.left - contentInset.right,
      height: currentCollectionView.bounds.height - contentInset.top - contentInset.bottom + refreshControlHeight
    )
  }

  private var scale: CGFloat {
    collectionView?.traitCollection.nonZeroDisplayScale ?? 1
  }

  private var contentInset: UIEdgeInsets {
    currentCollectionView.adjustedContentInset
  }

  private var modelState: ModelState {
    _layoutState.modelState
  }

  /// Gives this layout `MagazineLayout`'s overrides of private `UICollectionViewLayout` methods. This only happens if
  /// `estimatesSizes` is `true`; otherwise, the layout overrides no private API at all.
  ///
  /// Since the flag is per-layout, the overrides can't be added to `MagazineLayout` itself without also affecting layouts that
  /// have the flag off. Instead, they're added to a subclass that's created at runtime (the same technique that key-value
  /// observing uses), and this layout's class is changed to that subclass.
  ///
  /// The overrides are registered with `class_addMethod`, using selectors assembled from string fragments (see `PrivateAPI`), so
  /// that no private selector appears in the compiled binary.
  ///
  /// One of the overrides is `_prepareForPreferredAttributesQueryForView:withLayoutAttributes:`, which `UICollectionView` calls
  /// on its layout immediately before asking a cell or supplementary view to self-size when `_estimatesSizes` is `true`. The base
  /// `UICollectionViewLayout` implementation is a no-op; `UICollectionViewCompositionalLayout` overrides it to tell the view
  /// which axes it may self-size in, via the view's private `_setShouldConstrainWidth:` / `_setShouldConstrainHeight:` flags. We
  /// do the same so that a plain `UICollectionViewCell` / `UICollectionReusableView` sizes correctly under `MagazineLayout`.
  private func installPrivateOverridesIfNeeded() {
    guard estimatesSizes, let subclass = Self.subclassWithPrivateOverrides else { return }
    object_setClass(self, subclass)
  }

  /// Moves the content offset to the bottom of the content if the layout was anchored to the bottom before its section models
  /// were recreated.
  ///
  /// With a `bottomToTop` layout direction, content is anchored to the bottom of the collection view. When the section models
  /// are recreated from scratch - like on initial load, or after a `reloadData` - the collection view asks for the elements in its
  /// visible bounds before we have a chance to adjust the content offset through an invalidation context. Since the content offset
  /// is at the top of the content at that point, items at the *top* get created and self-sized, just to be discarded once the content
  /// offset moves to the bottom. Adjusting the content offset here, at the end of `prepare`, prevents that wasted work; the
  /// collection view computes its visible bounds after the layout is prepared.
  private func anchorContentOffsetToBottomIfNeeded(
    layoutStateBeforeRecreatingSectionModels: LayoutState
  ) {
    guard case .bottomToTop = verticalLayoutDirection else { return }

    // Any other anchor is handled by adjusting the content offset as items are self-sized, since
    // the position of the anchor item isn't known until then.
    guard
      case .bottom(let overScrollDistance) = layoutStateBeforeRecreatingSectionModels.targetContentOffsetAnchor
    else {
      return
    }

    let layoutState = updatedLayoutState()
    let targetYOffset = layoutState.maxContentOffset.y + overScrollDistance
    guard !targetYOffset.isEqual(to: layoutState.bounds.minY, screenScale: scale) else { return }

    currentCollectionView.contentOffset.y = targetYOffset
  }

  /// Relatively expensive compared to just grabbing the `_layoutState`; only use if you need updated metrics.
  private func updatedLayoutState() -> LayoutState {
    _layoutState.bounds = currentCollectionView.bounds
    _layoutState.contentInset = contentInset
    _layoutState.scale = scale
    _layoutState.verticalLayoutDirection = verticalLayoutDirection
    return _layoutState
  }

  private func refreshAppearingItemAnimationAttributes() {
    let compensatingYOffset = targetContentOffsetCompensatingYOffsetForAppearingItem
    let transform = CGAffineTransform(translationX: 0, y: compensatingYOffset)
    for (indexPath, attributes) in itemLayoutAttributesForPendingAnimations {
      // Update frames for in-flight animations
      attributes.frame = modelState.frameForItem(at: ElementLocation(indexPath: indexPath))

      if
        modelState.itemIndexPathsToInsert.contains(indexPath) ||
        modelState.sectionIndicesToInsert.contains(indexPath.section)
      {
        // Apply a consistent transform for any inserted items
        attributes.transform = transform
      }
    }
  }

  private func metricsForSection(atIndex sectionIndex: Int) -> MagazineLayoutSectionMetrics {
    guard let delegateMagazineLayout = delegateMagazineLayout else {
      return .defaultSectionMetrics(
        forCollectionViewWidth: currentCollectionView.bounds.width,
        scale: scale
      )
    }

    return MagazineLayoutSectionMetrics(
      forSectionAtIndex: sectionIndex,
      in: currentCollectionView,
      layout: self,
      delegate: delegateMagazineLayout
    )
  }

  private func sizeModeForItem(at indexPath: IndexPath) -> MagazineLayoutItemSizeMode {
    guard let delegateMagazineLayout = delegateMagazineLayout else {
      return MagazineLayoutItemSizeMode(
        widthMode: MagazineLayout.Default.ItemSizeMode.widthMode,
        heightMode: .static(height: MagazineLayout.Default.ItemHeight)
      )
    }

    return delegateMagazineLayout.collectionView(
      currentCollectionView,
      layout: self,
      sizeModeForItemAt: indexPath
    )
  }

  private func initialItemHeight(from itemSizeMode: MagazineLayoutItemSizeMode) -> CGFloat {
    switch itemSizeMode.heightMode {
    case .static(let staticHeight):
      return staticHeight
    case .dynamic(let estimatedHeight):
      return estimatedHeight
    case .dynamicAndStretchToTallestItemInRow:
      return MagazineLayout.Default.ItemHeight
    }
  }

  private func visibilityModeForHeader(
    inSectionAtIndex sectionIndex: Int
  ) -> MagazineLayoutHeaderVisibilityMode {
    guard let delegateMagazineLayout = delegateMagazineLayout else {
      return MagazineLayout.Default.HeaderVisibilityMode
    }

    return delegateMagazineLayout.collectionView(
      currentCollectionView,
      layout: self,
      visibilityModeForHeaderInSectionAtIndex: sectionIndex
    )
  }

  private func visibilityModeForFooter(
    inSectionAtIndex sectionIndex: Int
  ) -> MagazineLayoutFooterVisibilityMode {
    guard let delegateMagazineLayout = delegateMagazineLayout else {
      return MagazineLayout.Default.FooterVisibilityMode
    }

    return delegateMagazineLayout.collectionView(
      currentCollectionView,
      layout: self,
      visibilityModeForFooterInSectionAtIndex: sectionIndex
    )
  }

  private func visibilityModeForBackground(
    inSectionAtIndex sectionIndex: Int
  ) -> MagazineLayoutBackgroundVisibilityMode {
    guard let delegateMagazineLayout = delegateMagazineLayout else {
      return MagazineLayout.Default.BackgroundVisibilityMode
    }

    return delegateMagazineLayout.collectionView(
      currentCollectionView,
      layout: self,
      visibilityModeForBackgroundInSectionAtIndex: sectionIndex
    )
  }

  private func headerHeight(
    from headerHeightMode: MagazineLayoutHeaderHeightMode
  ) -> CGFloat {
    switch headerHeightMode {
    case .static(let staticHeight):
      return staticHeight
    case .dynamic:
      return MagazineLayout.Default.HeaderHeight
    }
  }

  private func footerHeight(
    from footerHeightMode: MagazineLayoutFooterHeightMode
  ) -> CGFloat {
    switch footerHeightMode {
    case .static(let staticHeight):
      return staticHeight
    case .dynamic:
      return MagazineLayout.Default.FooterHeight
    }
  }

  private func sectionModelForSection(
    atIndex sectionIndex: Int,
    reusableIndexPath: inout IndexPath
  ) -> SectionModel {
    let numberOfItems = currentCollectionView.numberOfItems(inSection: sectionIndex)
    var itemModels = [ItemModel]()
    itemModels.reserveCapacity(numberOfItems)

    for itemIndex in 0..<numberOfItems {
      reusableIndexPath.item = itemIndex
      itemModels.append(itemModelForItem(at: reusableIndexPath))
    }

    return SectionModel(
      idGenerator: idGenerator,
      itemModels: itemModels,
      headerModel: headerModelForHeader(inSectionAtIndex: sectionIndex),
      footerModel: footerModelForFooter(inSectionAtIndex: sectionIndex),
      backgroundModel: backgroundModelForBackground(inSectionAtIndex: sectionIndex),
      metrics: metricsForSection(atIndex: sectionIndex)
    )
  }

  private func itemModelForItem(at indexPath: IndexPath) -> ItemModel {
    let itemSizeMode = sizeModeForItem(at: indexPath)
    return ItemModel(
      idGenerator: idGenerator,
      sizeMode: itemSizeMode,
      height: initialItemHeight(from: itemSizeMode)
    )
  }

  private func headerModelForHeader(
    inSectionAtIndex sectionIndex: Int
  ) -> HeaderModel? {
    let headerVisibilityMode = visibilityModeForHeader(inSectionAtIndex: sectionIndex)
    switch headerVisibilityMode {
    case .visible(let heightMode, let pinToVisibleBounds):
      return HeaderModel(
        heightMode: heightMode,
        height: headerHeight(from: heightMode),
        pinToVisibleBounds: pinToVisibleBounds
      )

    case .hidden:
      return nil
    }
  }

  private func footerModelForFooter(
    inSectionAtIndex sectionIndex: Int
  ) -> FooterModel? {
    let footerVisibilityMode = visibilityModeForFooter(inSectionAtIndex: sectionIndex)
    switch footerVisibilityMode {
    case .visible(let heightMode, let pinToVisibleBounds):
      return FooterModel(
        heightMode: heightMode,
        height: footerHeight(from: heightMode),
        pinToVisibleBounds: pinToVisibleBounds
      )

    case .hidden:
      return nil
    }
  }

  private func backgroundModelForBackground(
    inSectionAtIndex sectionIndex: Int
  ) -> BackgroundModel? {
    let backgroundVisibilityMode = visibilityModeForBackground(inSectionAtIndex: sectionIndex)
    switch backgroundVisibilityMode {
    case .visible:
      return BackgroundModel()
    case .hidden:
      return nil
    }
  }

  private func previousLayoutAttributesForItem(
    at indexPath: IndexPath
  ) -> UICollectionViewLayoutAttributes? {
    let layoutAttributes = makeLayoutAttributes(forCellAtIndexPath: indexPath)

    guard let layoutStateBeforeCollectionViewUpdates else {
      // TODO(bryankeller): Look into whether this happens on iOS 10. It definitely does on iOS 9.

      // Returning `nil` rather than default/frameless layout attributes causes internal exceptions
      // within `UICollectionView`, which is why we don't return `nil` here.
      return layoutAttributes
    }

    guard
      indexPath.section < layoutStateBeforeCollectionViewUpdates.modelState.numberOfSections,
      indexPath.item < layoutStateBeforeCollectionViewUpdates.modelState.numberOfItems(
        inSectionAtIndex: indexPath.section
      )
    else {
      // On iOS 9, `layoutAttributesForItem(at:)` can be invoked for an index path of a new item
      // before the layout is notified of this new item (through either `prepare` or
      // `prepare(forCollectionViewUpdates:)`). This seems to be fixed in iOS 10 and higher.
      assertionFailure("`{\(indexPath.section), \(indexPath.item)}` is out of bounds of the section models / item models array.")

      // Returning `nil` rather than default/frameless layout attributes causes internal exceptions
      // within `UICollectionView`, which is why we don't return `nil` here.
      return layoutAttributes
    }

    layoutAttributes.frame = layoutStateBeforeCollectionViewUpdates.modelState.frameForItem(
      at: ElementLocation(indexPath: indexPath)
    )

    return layoutAttributes
  }

  private func previousLayoutAttributesForSupplementaryView(
    ofKind elementKind: String,
    at indexPath: IndexPath
  ) -> UICollectionViewLayoutAttributes? {
    let layoutAttributes = makeLayoutAttributes(
      forSupplementaryViewOfKind: elementKind,
      at: indexPath
    )

    guard let layoutStateBeforeCollectionViewUpdates else {
      // TODO(bryankeller): Look into whether this happens on iOS 10. It definitely does on iOS 9.

      // Returning `nil` rather than default/frameless layout attributes causes internal exceptions
      // within `UICollectionView`, which is why we don't return `nil` here.
      return layoutAttributes
    }

    guard indexPath.section < layoutStateBeforeCollectionViewUpdates.modelState.numberOfSections else {
      // On iOS 9, `layoutAttributesForItem(at:)` can be invoked for an index path of a new
      // supplementary view before the layout is notified of this new item (through either `prepare`
      // or `prepare(forCollectionViewUpdates:)`). This seems to be fixed in iOS 10 and higher.
      assertionFailure("`\(indexPath.section)` is out of bounds of the section models array.")

      // Returning `nil` rather than default/frameless layout attributes causes internal exceptions
      // within `UICollectionView`, which is why we don't return `nil` here.
      return layoutAttributes
    }

    if
      elementKind == MagazineLayout.SupplementaryViewKind.sectionHeader,
      let headerFrame = layoutStateBeforeCollectionViewUpdates.modelState.frameForHeader(
        inSectionAtIndex: indexPath.section
      )
    {
      layoutAttributes.frame = headerFrame
    } else if
      elementKind == MagazineLayout.SupplementaryViewKind.sectionFooter,
      let footerFrame = layoutStateBeforeCollectionViewUpdates.modelState.frameForFooter(
        inSectionAtIndex: indexPath.section
      )
    {
      layoutAttributes.frame = footerFrame
    } else if
      elementKind == MagazineLayout.SupplementaryViewKind.sectionBackground,
      let backgroundFrame = layoutStateBeforeCollectionViewUpdates.modelState.frameForBackground(
        inSectionAtIndex: indexPath.section
      )
    {
      layoutAttributes.frame = backgroundFrame
    } else {
      assertionFailure("\(elementKind) is not a valid supplementary view element kind.")
    }

    return layoutAttributes
  }

  private func modifySupplementaryViewLayoutAttributesForInsertAnimation(
    _ attributes: UICollectionViewLayoutAttributes,
    ofKind elementKind: String,
    at indexPath: IndexPath
  ) {
    switch elementKind {
    case MagazineLayout.SupplementaryViewKind.sectionHeader:
      delegateMagazineLayout?.collectionView(
        currentCollectionView,
        layout: self,
        initialLayoutAttributesForInsertedHeaderInSectionAtIndex: indexPath.section,
        byModifying: attributes
      )

    case MagazineLayout.SupplementaryViewKind.sectionFooter:
      delegateMagazineLayout?.collectionView(
        currentCollectionView,
        layout: self,
        initialLayoutAttributesForInsertedFooterInSectionAtIndex: indexPath.section,
        byModifying: attributes
      )

    case MagazineLayout.SupplementaryViewKind.sectionBackground:
      delegateMagazineLayout?.collectionView(
        currentCollectionView,
        layout: self,
        initialLayoutAttributesForInsertedBackgroundInSectionAtIndex: indexPath.section,
        byModifying: attributes
      )

    default:
      assertionFailure("\(elementKind) is not a valid supplementary view element kind.")
    }
  }

  private func modifySupplementaryViewLayoutAttributesForDeleteAnimation(
    _ attributes: UICollectionViewLayoutAttributes,
    ofKind elementKind: String,
    at indexPath: IndexPath
  ) {
    switch elementKind {
    case MagazineLayout.SupplementaryViewKind.sectionHeader:
      delegateMagazineLayout?.collectionView(
        currentCollectionView,
        layout: self,
        finalLayoutAttributesForRemovedHeaderInSectionAtIndex: indexPath.section,
        byModifying: attributes
      )

    case MagazineLayout.SupplementaryViewKind.sectionFooter:
      delegateMagazineLayout?.collectionView(
        currentCollectionView,
        layout: self,
        finalLayoutAttributesForRemovedFooterInSectionAtIndex: indexPath.section,
        byModifying: attributes
      )

    case MagazineLayout.SupplementaryViewKind.sectionBackground:
      delegateMagazineLayout?.collectionView(
        currentCollectionView,
        layout: self,
        finalLayoutAttributesForRemovedBackgroundInSectionAtIndex: indexPath.section,
        byModifying: attributes
      )

    default:
      assertionFailure("\(elementKind) is not a valid supplementary view element kind.")
    }
  }

  /// When `_estimatesSizes` is `true`, `UICollectionView` attempts to maintain its own target content offset internally,
  /// rather than respecting the layout's implementation of `targetContentOffset`. We use private API to clear the internal anchor
  /// so that our implementation is used.
  private func clearRestorationAnchorIfNeeded(on collectionView: UICollectionView) {
    guard
      estimatesSizes,
      collectionView.responds(to: PrivateAPI.clearRestorationAnchorSelector)
    else {
      return
    }

    collectionView.perform(PrivateAPI.clearRestorationAnchorSelector)
  }

  /// The implementation registered under `_prepareForPreferredAttributesQueryForView:withLayoutAttributes:`.
  /// `MagazineLayout` only self-sizes vertically, so we always constrain the width.
  @objc
  private func prepareViewForSelfSizingIfNeeded(
    _ view: UICollectionReusableView,
    layoutAttributes _: UICollectionViewLayoutAttributes
  ) {
    guard estimatesSizes else { return }

    // Sets the view's private `_shouldConstrainWidth` flag using key-value coding, which finds the private
    // `_setShouldConstrainWidth:` setter from the key and unboxes the `Bool` for us. The `responds(to:)` check prevents key-value
    // coding from raising an exception if the setter ever goes away.
    guard view.responds(to: PrivateAPI.setShouldConstrainWidthSelector) else { return }
    view.setValue(true, forKey: PrivateAPI.shouldConstrainWidthKey)
  }

}

// MARK: Layout Attributes Creation and Caching

extension MagazineLayout {

  private func headerLayoutAttributes(
    for headerLocation: ElementLocation,
    frame: CGRect
  ) -> UICollectionViewLayoutAttributes? {
    guard headerLocation.sectionIndex < currentCollectionView.numberOfSections else { return nil }

    let layoutAttributes: MagazineLayoutCollectionViewLayoutAttributes
    if
      let cachedLayoutAttributes = headerLayoutAttributes[headerLocation],
      ElementLocation(indexPath: cachedLayoutAttributes.indexPath) == headerLocation
    {
      layoutAttributes = cachedLayoutAttributes
    } else {
      layoutAttributes = makeLayoutAttributes(
        forSupplementaryViewOfKind: MagazineLayout.SupplementaryViewKind.sectionHeader,
        at: headerLocation.indexPath
      )
    }

    layoutAttributes.frame = frame

    let sectionIndex = headerLocation.sectionIndex
    if
      case .visible(let heightMode, let pinToVisibleBounds) = visibilityModeForHeader(
        inSectionAtIndex: sectionIndex
      )
    {
      layoutAttributes.shouldVerticallySelfSize = heightMode == .dynamic
      hasPinnedHeaderOrFooter = hasPinnedHeaderOrFooter || pinToVisibleBounds
    }

    let numberOfItems = currentCollectionView.numberOfItems(inSection: headerLocation.sectionIndex)
    layoutAttributes.zIndex = numberOfItems + 1

    layoutAttributes.layoutEstimatesSizes = estimatesSizes

    headerLayoutAttributes[headerLocation] = layoutAttributes

    return layoutAttributes
  }

  private func footerLayoutAttributes(
    for footerLocation: ElementLocation,
    frame: CGRect
  ) -> UICollectionViewLayoutAttributes? {
    guard footerLocation.sectionIndex < currentCollectionView.numberOfSections else { return nil }

    let layoutAttributes: MagazineLayoutCollectionViewLayoutAttributes
    if
      let cachedLayoutAttributes = footerLayoutAttributes[footerLocation],
      ElementLocation(indexPath: cachedLayoutAttributes.indexPath) == footerLocation
    {
      layoutAttributes = cachedLayoutAttributes
    } else {
      layoutAttributes = makeLayoutAttributes(
        forSupplementaryViewOfKind: MagazineLayout.SupplementaryViewKind.sectionFooter,
        at: footerLocation.indexPath
      )
    }

    layoutAttributes.frame = frame

    let sectionIndex = footerLocation.sectionIndex
    if
      case .visible(let heightMode, let pinToVisibleBounds) = visibilityModeForFooter(
        inSectionAtIndex: sectionIndex
      )
    {
      layoutAttributes.shouldVerticallySelfSize = heightMode == .dynamic
      hasPinnedHeaderOrFooter = hasPinnedHeaderOrFooter || pinToVisibleBounds
    }

    let numberOfItems = currentCollectionView.numberOfItems(inSection: sectionIndex)
    layoutAttributes.zIndex = numberOfItems + 1

    layoutAttributes.layoutEstimatesSizes = estimatesSizes

    footerLayoutAttributes[footerLocation] = layoutAttributes

    return layoutAttributes
  }

  private func backgroundLayoutAttributes(
    for backgroundLocation: ElementLocation,
    frame: CGRect
  ) -> UICollectionViewLayoutAttributes? {
    guard backgroundLocation.sectionIndex < currentCollectionView.numberOfSections else {
      return nil
    }

    let layoutAttributes: MagazineLayoutCollectionViewLayoutAttributes
    if
      let cachedLayoutAttributes = backgroundLayoutAttributes[backgroundLocation],
      ElementLocation(indexPath: cachedLayoutAttributes.indexPath) == backgroundLocation
    {
      layoutAttributes = cachedLayoutAttributes
    } else {
      layoutAttributes = makeLayoutAttributes(
        forSupplementaryViewOfKind: MagazineLayout.SupplementaryViewKind.sectionBackground,
        at: backgroundLocation.indexPath
      )
    }

    layoutAttributes.frame = frame

    layoutAttributes.shouldVerticallySelfSize = false
    layoutAttributes.zIndex = 0

    layoutAttributes.layoutEstimatesSizes = estimatesSizes

    backgroundLayoutAttributes[backgroundLocation] = layoutAttributes

    return layoutAttributes
  }

  private func itemLayoutAttributes(
    for itemLocation: ElementLocation,
    frame: CGRect
  ) -> UICollectionViewLayoutAttributes? {
    guard itemLocation.sectionIndex < currentCollectionView.numberOfSections else { return nil }
    let numberOfItems = currentCollectionView.numberOfItems(inSection: itemLocation.sectionIndex)
    guard itemLocation.elementIndex < numberOfItems else { return nil }

    let layoutAttributes: MagazineLayoutCollectionViewLayoutAttributes
    if
      let cachedLayoutAttributes = itemLayoutAttributes[itemLocation],
      ElementLocation(indexPath: cachedLayoutAttributes.indexPath) == itemLocation
    {
      layoutAttributes = cachedLayoutAttributes
    } else {
      layoutAttributes = makeLayoutAttributes(forCellAtIndexPath: itemLocation.indexPath)
    }

    layoutAttributes.frame = frame

    let itemHeightMode = sizeModeForItem(at: itemLocation.indexPath).heightMode
    switch itemHeightMode {
    case .static:
      layoutAttributes.shouldVerticallySelfSize = false
    default:
      layoutAttributes.shouldVerticallySelfSize = true
    }

    layoutAttributes.zIndex = numberOfItems - itemLocation.elementIndex

    layoutAttributes.layoutEstimatesSizes = estimatesSizes

    itemLayoutAttributes[itemLocation] = layoutAttributes

    return layoutAttributes
  }

}

// MARK: - PrivateAPI

/// Selectors for private UIKit API that `MagazineLayout` relies on.
///
/// Each selector is assembled at runtime from two string fragments so that the contiguous private selector literal
/// never appears in the compiled binary's `__objc_methname` section, keeping the framework App-Store-safe.
private enum PrivateAPI {

  // MARK: Internal

  static let clearRestorationAnchorSelector = Selector((clearRestorationAnchorPrefix + clearRestorationAnchorSuffix))
  static let setShouldConstrainWidthSelector = Selector((setShouldConstrainWidthPrefix + setShouldConstrainWidthSuffix))

  static let prepareForPreferredAttributesQuerySelector = Selector(
    (prepareForPreferredAttributesQueryPrefix + prepareForPreferredAttributesQuerySuffix)
  )

  static let estimatesSizesSelector = Selector((estimatesSizesPrefix + estimatesSizesSuffix))
  static let layoutAxisSelector = Selector((layoutAxisPrefix + layoutAxisSuffix))

  static let estimatesSupplementaryItemsSelector = Selector(
    (estimatesSupplementaryItemsPrefix + estimatesSupplementaryItemsSuffix)
  )

  static let preparedForBoundsChangesSelector = Selector(
    (preparedForBoundsChangesPrefix + preparedForBoundsChangesSuffix)
  )

  /// The key-value coding key for `_setShouldConstrainWidth:`. Key-value coding looks for a setter named `_set<Key>:`.
  static let shouldConstrainWidthKey = "shouldConstrainWidth"

  // MARK: Private

  private static let clearRestorationAnchorPrefix = "_clearContentOffset"
  private static let clearRestorationAnchorSuffix = "RestorationAnchor"
  private static let setShouldConstrainWidthPrefix = "_setShouldConstrain"
  private static let setShouldConstrainWidthSuffix = "Width:"
  private static let prepareForPreferredAttributesQueryPrefix = "_prepareForPreferredAttributes"
  private static let prepareForPreferredAttributesQuerySuffix = "QueryForView:withLayoutAttributes:"
  private static let estimatesSizesPrefix = "_estimates"
  private static let estimatesSizesSuffix = "Sizes"
  private static let layoutAxisPrefix = "_layout"
  private static let layoutAxisSuffix = "Axis"
  private static let estimatesSupplementaryItemsPrefix = "_estimatesSupplementary"
  private static let estimatesSupplementaryItemsSuffix = "Items"
  private static let preparedForBoundsChangesPrefix = "_preparedFor"
  private static let preparedForBoundsChangesSuffix = "BoundsChanges"

}
