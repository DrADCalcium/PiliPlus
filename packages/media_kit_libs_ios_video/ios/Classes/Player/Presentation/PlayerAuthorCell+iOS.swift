#if os(iOS)
import UIKit

/// Profile pictures and names have a separate tap target in the notes list.
/// Rank entries use the entire row for the member link.
final class PlayerAuthorCell: UITableViewCell {
  private let avatar = PlayerImage()
  private let position = UILabel()
  private let nameLabel = UILabel()
  private let detail = UILabel()
  private let badge = UILabel()
  private let summary = UILabel()
  private let more = UILabel()
  private let separator = UIView()
  private let profile = UIButton(type: .custom)
  private var rank = false
  var showAuthor: (() -> Void)?

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    backgroundColor = .clear
    selectionStyle = .none
    avatar.clipsToBounds = true
    avatar.contentMode = .scaleAspectFill
    position.font = .italicSystemFont(ofSize: 16)
    position.textAlignment = .center
    detail.font = .systemFont(ofSize: 12)
    badge.font = .systemFont(ofSize: 11, weight: .medium)
    summary.numberOfLines = 0
    more.font = .systemFont(ofSize: 14)
    more.text = "查看全部"
    profile.addTarget(self, action: #selector(author), for: .touchUpInside)
    for view in [avatar, position, nameLabel, detail, badge, summary, more, separator, profile] {
      contentView.addSubview(view)
    }
  }
  required init?(coder: NSCoder) { nil }

  override func prepareForReuse() {
    super.prepareForReuse()
    avatar.clear()
    showAuthor = nil
  }
  @objc private func author() { showAuthor?() }

  private static func attributed(_ text: String) -> NSAttributedString {
    let paragraph = NSMutableParagraphStyle()
    paragraph.minimumLineHeight = 24.5
    paragraph.maximumLineHeight = 24.5
    return NSAttributedString(string: text, attributes: [
      .font: UIFont.systemFont(ofSize: 14), .paragraphStyle: paragraph
    ])
  }

  static func height(_ row: PlayerMap, width: CGFloat) -> CGFloat {
    let text = row.string("note")
    guard !text.isEmpty else { return 60 }
    let size = CGSize(width: max(1,width - 70), height: .greatestFiniteMagnitude)
    return 85 + ceil(attributed(text).boundingRect(with: size,
      options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height)
  }

  func show(_ row: PlayerMap, rank: Bool, index: Int, foreground: UIColor, accent: UIColor) {
    self.rank = rank
    avatar.show(row.string("cover"), edge: 132)
    avatar.backgroundColor = foreground.withAlphaComponent(0.06)
    nameLabel.text = row.string("title")
    nameLabel.font = .systemFont(ofSize: rank ? 14 : 13)
    nameLabel.textColor = row.color("nameColor", rank ? foreground : foreground.withAlphaComponent(0.7))
    detail.text = row.string("duration")
    detail.textColor = foreground.withAlphaComponent(0.6)
    badge.text = row.string("badge")
    badge.textColor = row.color("badgeColor", accent)
    position.isHidden = !rank
    position.text = String(index + 1)
    position.textColor = row.color("positionColor", foreground.withAlphaComponent(0.6))
    summary.attributedText = Self.attributed(row.string("note"))
    summary.textColor = foreground
    summary.isHidden = rank || row.string("note").isEmpty
    more.textColor = accent
    more.isHidden = summary.isHidden
    separator.isHidden = rank
    separator.backgroundColor = foreground.withAlphaComponent(0.1)
    profile.isHidden = rank || !row.flag("hold")
    profile.accessibilityLabel = nameLabel.text
    setNeedsLayout()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let w = contentView.bounds.width, h = contentView.bounds.height
    if rank {
      position.frame = CGRect(x: 10,y: 0,width: 32,height: h)
      avatar.frame = CGRect(x: 52,y: 9,width: 42,height: 42)
      let score = min(w * 0.25,ceil(detail.intrinsicContentSize.width))
      detail.frame = CGRect(x: w - 16 - score,y: 0,width: score,height: h)
      let space = max(1,w - 124 - score)
      nameLabel.frame = CGRect(x: 104,y: badge.text?.isEmpty == false ? 9 : 19,width: space,height: 22)
      badge.frame = CGRect(x: 104,y: 32,width: space,height: 18)
    } else {
      avatar.frame = CGRect(x: 12,y: 12,width: 34,height: 34)
      profile.frame = CGRect(x: 0,y: 0,width: w,height: 49)
      let space = max(1,w - 70)
      let name = min(max(1,space - 42),ceil(nameLabel.intrinsicContentSize.width))
      nameLabel.frame = CGRect(x: 58,y: 10,width: name,height: 18)
      badge.frame = CGRect(x: 64 + name,y: 10,width: max(1,space - name - 6),height: 18)
      detail.frame = CGRect(x: 58,y: 31,width: space,height: 16)
      summary.frame = CGRect(x: 58,y: 51,width: space,height: max(0,h - 85))
      more.frame = CGRect(x: 58,y: h - 34,width: space,height: 24)
      separator.frame = CGRect(x: 12,y: h - 0.5,width: max(0,w - 24),height: 0.5)
    }
    avatar.layer.cornerRadius = avatar.bounds.width / 2
  }
}
#endif
