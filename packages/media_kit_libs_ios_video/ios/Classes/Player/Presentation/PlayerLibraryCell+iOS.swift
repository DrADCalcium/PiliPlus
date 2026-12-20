#if os(iOS)
import UIKit

/// Episode, playlist and viewpoint rows share the same thumbnail geometry.
/// Parts scroll independently so that selecting a part never selects its row.
final class PlayerLibraryCell: UITableViewCell, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
  private let cover = PlayerImage()
  private let label = UILabel()
  private let note = UILabel()
  private let badge = UILabel()
  private let duration = UILabel()
  private let removal = UIButton(type: .system)
  private var parts: [PlayerMap] = []
  private var rail: UICollectionView?
  private var accent = UIColor.systemBlue
  private var foreground = UIColor.label
  var choose: ((String, Int) -> Void)?

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    selectionStyle = .none
    backgroundColor = .clear
    cover.clipsToBounds = true
    cover.contentMode = .scaleAspectFill
    cover.layer.cornerRadius = 6
    cover.backgroundColor = UIColor.gray.withAlphaComponent(0.12)
    contentView.addSubview(cover)
    label.numberOfLines = 2
    label.font = .systemFont(ofSize: 14)
    note.numberOfLines = 2
    note.font = .systemFont(ofSize: 12)
    contentView.addSubview(label)
    contentView.addSubview(note)
    for chip in [badge, duration] {
      chip.textAlignment = .center
      chip.textColor = .white
      chip.font = .systemFont(ofSize: 11)
      chip.layer.cornerRadius = 4
      chip.clipsToBounds = true
      cover.addSubview(chip)
    }
    duration.backgroundColor = UIColor.black.withAlphaComponent(0.62)
    removal.setImage(UIImage(systemName: "trash"), for: .normal)
    removal.accessibilityLabel = "移出列表"
    removal.addTarget(self, action: #selector(removeItem), for: .touchUpInside)
    contentView.addSubview(removal)
    let press = UILongPressGestureRecognizer(target: self, action: #selector(hold(_:)))
    contentView.addGestureRecognizer(press)
  }
  required init?(coder: NSCoder) { nil }

  override func prepareForReuse() {
    super.prepareForReuse()
    cover.clear()
    choose = nil
    parts.removeAll()
  }

  @objc private func removeItem() { choose?("remove", -1) }
  @objc private func hold(_ recognizer: UILongPressGestureRecognizer) {
    let point = recognizer.location(in: contentView)
    if recognizer.state == .began && point.y < 110 {
      choose?(!removal.isHidden && removal.frame.contains(point) ? "remove" : "hold", -1)
    }
  }

  func show(_ row: PlayerMap, accent: UIColor, foreground: UIColor) {
    self.accent = accent
    self.foreground = foreground
    let current = row.flag("current")
    cover.show(row.string("cover"))
    label.text = row.string("title")
    label.textColor = current ? accent : foreground
    label.font = .systemFont(ofSize: 14, weight: current ? .semibold : .regular)
    note.text = row.string("note")
    note.textColor = foreground.withAlphaComponent(0.65)
    badge.text = row.string("badge")
    badge.isHidden = row.string("badge").isEmpty
    badge.backgroundColor = accent
    duration.text = row.string("duration")
    duration.isHidden = row.string("duration").isEmpty
    let cached = row.flag("downloaded")
    removal.isHidden = !row.flag("remove") && !cached
    removal.isUserInteractionEnabled = !cached
    removal.setImage(UIImage(systemName: cached ? "checkmark.circle.fill" : "trash"),for:.normal)
    removal.accessibilityLabel = cached ? "已缓存" : "移出列表"
    removal.tintColor = note.textColor
    parts = row["parts"] as? [PlayerMap] ?? []
    if !parts.isEmpty && rail == nil {
      let flow = UICollectionViewFlowLayout()
      flow.scrollDirection = .horizontal
      flow.itemSize = CGSize(width: 126, height: 44)
      flow.minimumLineSpacing = 10
      let view = UICollectionView(frame: .zero, collectionViewLayout: flow)
      view.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "part")
      view.backgroundColor = .clear
      view.showsHorizontalScrollIndicator = false
      view.delegate = self
      view.dataSource = self
      contentView.addSubview(view)
      rail = view
    }
    rail?.isHidden = parts.isEmpty
    rail?.reloadData()
    setNeedsLayout()
    if let rail, !parts.isEmpty {
      layoutIfNeeded()
      let selected = parts.firstIndex { $0.flag("current") } ?? 0
      rail.scrollToItem(at: IndexPath(item: selected, section: 0), at: .centeredHorizontally, animated: false)
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let w = contentView.bounds.width
    let width = min(160, max(60, (w - 26) * 0.47))
    let height = min(100, width * 0.625)
    cover.frame = CGRect(x: 12, y: (110 - height) / 2, width: width, height: height)
    let inset = cover.frame.maxX + 10
    label.frame = CGRect(x: inset, y: 9, width: max(1, w - inset - 10), height: 42)
    let end: CGFloat = removal.isHidden ? 10 : 42
    note.frame = CGRect(x: inset, y: 54, width: max(1, w - inset - end), height: 42)
    removal.frame = CGRect(x: w - 42, y: 54, width: 40, height: 42)
    for chip in [duration,badge] {
      let size = min(width - 8, ceil(chip.intrinsicContentSize.width) + 10)
      chip.frame = CGRect(x: width - size - 4, y: chip === badge ? 4 : height - 23, width: size, height: 19)
    }
    rail?.frame = CGRect(x: 12, y: 115, width: max(0, w - 24), height: 45)
  }

  func collectionView(_ view: UICollectionView, numberOfItemsInSection section: Int) -> Int { parts.count }

  func collectionView(_ view: UICollectionView, cellForItemAt index: IndexPath) -> UICollectionViewCell {
    let cell = view.dequeueReusableCell(withReuseIdentifier: "part", for: index)
    let item = parts[index.item]
    let text: UILabel
    if let existing = cell.contentView.viewWithTag(1) as? UILabel { text = existing }
    else {
      text = UILabel()
      text.tag = 1
      text.numberOfLines = 2
      text.font = .systemFont(ofSize: 12)
      text.frame = cell.contentView.bounds.insetBy(dx: 6, dy: 2)
      text.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      cell.contentView.addSubview(text)
      cell.contentView.layer.cornerRadius = 6
    }
    let color = item.flag("current") ? accent : foreground
    text.text = (item.flag("downloaded") ? "✓ " : "") + item.string("title")
    text.textColor = color
    cell.contentView.backgroundColor = color.withAlphaComponent(0.08)
    return cell
  }
  func collectionView(_ view: UICollectionView, didSelectItemAt path: IndexPath) {
    if !parts[path.item].flag("downloaded") { choose?("part", path.item) }
  }
}
#endif
