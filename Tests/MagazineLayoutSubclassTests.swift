// Created by Aryan Patil on 12/18/26.
// Copyright © 2026 Airbnb Inc. All rights reserved.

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

import MagazineLayout
import UIKit
import XCTest

// MARK: - MagazineLayoutSubclassTests

final class MagazineLayoutSubclassTests: XCTestCase {

  func testCustomLayoutAttributesCopyAndEquality() {
    let attributesA = CustomLayoutAttributes(forCellWith: IndexPath(item: 0, section: 0))
    attributesA.customTag = 7

    let attributesB = CustomLayoutAttributes(forCellWith: IndexPath(item: 0, section: 0))
    attributesB.customTag = 99

    XCTAssertNotEqual(attributesA, attributesB)

    let copiedAttributes = attributesA.copy() as? CustomLayoutAttributes
    XCTAssertNotNil(copiedAttributes)
    XCTAssertEqual(copiedAttributes, attributesA)
    XCTAssertEqual(copiedAttributes?.customTag, 7)
  }

  func testSubclassReturnsCustomLayoutAttributesForItemsAndSupplementaryViews() {
    let layout = CustomMagazineLayout()
    let dataSource = StubDataSource()
    let delegate = StubDelegate()

    let collectionView = UICollectionView(
      frame: CGRect(x: 0, y: 0, width: 320, height: 480),
      collectionViewLayout: layout
    )

    collectionView.dataSource = dataSource
    collectionView.delegate = delegate
    collectionView.reloadData()

    layout.invalidateLayout()
    layout.prepare()

    let itemAttributes = layout.layoutAttributesForItem(
      at: IndexPath(item: 0, section: 0)
    ) as? CustomLayoutAttributes

    XCTAssertEqual(itemAttributes?.customTag, 1)

    let headerAttributes = layout.layoutAttributesForSupplementaryView(
      ofKind: MagazineLayout.SupplementaryViewKind.sectionHeader,
      at: IndexPath(item: 0, section: 0)
    ) as? CustomLayoutAttributes

    XCTAssertEqual(headerAttributes?.customTag, 2)

    let footerAttributes = layout.layoutAttributesForSupplementaryView(
      ofKind: MagazineLayout.SupplementaryViewKind.sectionFooter,
      at: IndexPath(item: 0, section: 0)
    ) as? CustomLayoutAttributes

    XCTAssertEqual(footerAttributes?.customTag, 3)

    let backgroundAttributes = layout.layoutAttributesForSupplementaryView(
      ofKind: MagazineLayout.SupplementaryViewKind.sectionBackground,
      at: IndexPath(item: 0, section: 0)
    ) as? CustomLayoutAttributes

    XCTAssertEqual(backgroundAttributes?.customTag, 4)

    let elementsAttributes = layout.layoutAttributesForElements(
      in: CGRect(x: 0, y: 0, width: 320, height: 480)
    )

    XCTAssertEqual(elementsAttributes?.count, 5)
    XCTAssertTrue(elementsAttributes?.allSatisfy { $0 is CustomLayoutAttributes } ?? false)
  }

}

// MARK: - CustomLayoutAttributes

private final class CustomLayoutAttributes: MagazineLayoutCollectionViewLayoutAttributes {

  var customTag = 0

  override func copy(with zone: NSZone? = nil) -> Any {
    let copy = super.copy(with: zone) as! CustomLayoutAttributes
    copy.customTag = customTag
    return copy
  }

  override func isEqual(_ object: Any?) -> Bool {
    super.isEqual(object) && customTag == (object as? CustomLayoutAttributes)?.customTag
  }

}

// MARK: - CustomMagazineLayout

private final class CustomMagazineLayout: MagazineLayout {

  override class var layoutAttributesClass: AnyClass {
    CustomLayoutAttributes.self
  }

  override func makeLayoutAttributes(
    forCellAtIndexPath indexPath: IndexPath
  ) -> MagazineLayoutCollectionViewLayoutAttributes {
    let attributes = CustomLayoutAttributes(forCellWith: indexPath)
    attributes.customTag = 1
    return attributes
  }

  override func makeLayoutAttributes(
    forSupplementaryViewOfKind elementKind: String,
    at indexPath: IndexPath
  ) -> MagazineLayoutCollectionViewLayoutAttributes {
    let attributes = CustomLayoutAttributes(
      forSupplementaryViewOfKind: elementKind,
      with: indexPath
    )

    switch elementKind {
    case MagazineLayout.SupplementaryViewKind.sectionHeader:
      attributes.customTag = 2
    case MagazineLayout.SupplementaryViewKind.sectionFooter:
      attributes.customTag = 3
    case MagazineLayout.SupplementaryViewKind.sectionBackground:
      attributes.customTag = 4
    default:
      break
    }

    return attributes
  }

}

// MARK: - StubDataSource

private final class StubDataSource: NSObject, UICollectionViewDataSource {

  func numberOfSections(in _: UICollectionView) -> Int {
    1
  }

  func collectionView(_: UICollectionView, numberOfItemsInSection _: Int) -> Int {
    2
  }

  func collectionView(
    _: UICollectionView,
    cellForItemAt _: IndexPath
  ) -> UICollectionViewCell {
    UICollectionViewCell()
  }

}

// MARK: - StubDelegate

private final class StubDelegate: NSObject, UICollectionViewDelegateMagazineLayout {

  func collectionView(
    _: UICollectionView,
    layout _: UICollectionViewLayout,
    sizeModeForItemAt _: IndexPath
  ) -> MagazineLayoutItemSizeMode {
    MagazineLayoutItemSizeMode(
      widthMode: .fullWidth(respectsHorizontalInsets: true),
      heightMode: .static(height: 40)
    )
  }

  func collectionView(
    _: UICollectionView,
    layout _: UICollectionViewLayout,
    visibilityModeForHeaderInSectionAtIndex _: Int
  ) -> MagazineLayoutHeaderVisibilityMode {
    .visible(heightMode: .static(height: 30), pinToVisibleBounds: false)
  }

  func collectionView(
    _: UICollectionView,
    layout _: UICollectionViewLayout,
    visibilityModeForFooterInSectionAtIndex _: Int
  ) -> MagazineLayoutFooterVisibilityMode {
    .visible(heightMode: .static(height: 30), pinToVisibleBounds: false)
  }

  func collectionView(
    _: UICollectionView,
    layout _: UICollectionViewLayout,
    visibilityModeForBackgroundInSectionAtIndex _: Int
  ) -> MagazineLayoutBackgroundVisibilityMode {
    .visible
  }

  func collectionView(
    _: UICollectionView,
    layout _: UICollectionViewLayout,
    horizontalSpacingForItemsInSectionAtIndex _: Int
  ) -> CGFloat {
    0
  }

  func collectionView(
    _: UICollectionView,
    layout _: UICollectionViewLayout,
    verticalSpacingForElementsInSectionAtIndex _: Int
  ) -> CGFloat {
    0
  }

  func collectionView(
    _: UICollectionView,
    layout _: UICollectionViewLayout,
    insetsForSectionAtIndex _: Int
  ) -> UIEdgeInsets {
    .zero
  }

  func collectionView(
    _: UICollectionView,
    layout _: UICollectionViewLayout,
    insetsForItemsInSectionAtIndex _: Int
  ) -> UIEdgeInsets {
    .zero
  }

}
