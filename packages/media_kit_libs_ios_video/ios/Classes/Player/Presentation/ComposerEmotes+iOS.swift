#if os(iOS)
import UIKit
import ImageIO

/// Decode only visible emoji at their display size. Clear pending work when
/// cells are recycled or the keyboard is closed.
private final class EmoteCell: UICollectionViewCell {
  private let image = UIImageView()
  private let fallback = UILabel()
  private var task: URLSessionDataTask?
  private var key: String?
  private static let cache: NSCache<NSString,UIImage> = {
    let cache = NSCache<NSString,UIImage>()
    cache.totalCostLimit = 6 * 1024 * 1024
    cache.countLimit = 128
    return cache
  }()

  override init(frame: CGRect) {
    super.init(frame: frame)
    isAccessibilityElement = true
    accessibilityTraits = .button
    image.contentMode = .scaleAspectFit
    contentView.addSubview(image)
    fallback.font = .systemFont(ofSize: 11)
    fallback.adjustsFontSizeToFitWidth = true
    fallback.textAlignment = .center
    contentView.addSubview(fallback)
    contentView.layer.cornerRadius = 6
  }
  required init?(coder:NSCoder) { nil }
  deinit { task?.cancel() }
  override func prepareForReuse() {
    super.prepareForReuse()
    task?.cancel()
    task = nil
    key = nil
    image.image = nil
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    image.frame = contentView.bounds.insetBy(dx: 3, dy: 3)
    fallback.frame = contentView.bounds
  }

  func configure(_ raw: String, title: String, tint: UIColor, session: URLSession) {
    task?.cancel()
    accessibilityLabel = title
    fallback.text = title
    fallback.textColor = tint
    fallback.isHidden = false
    image.image = nil
    key = raw
    if let old = Self.cache.object(forKey: raw as NSString) {
      image.image = old
      fallback.isHidden = true
      return
    }
    let normalized = raw.hasPrefix("//") ? "https:" + raw : raw
    guard var parts = URLComponents(string: normalized), let host = parts.host?.lowercased(),
          parts.user == nil, parts.password == nil, parts.port == nil,
          ["hdslb.com","biliimg.com","bilibili.com","biligame.com"].contains(where: {
            host == $0 || host.hasSuffix("." + $0)
          }) else { return }
    parts.scheme = "https"
    guard let url = parts.url else { return }
    task = session.dataTask(with:url) { [weak self] data, response, error in
      guard error == nil, let data, data.count <= 4 * 1024 * 1024,
            (response as? HTTPURLResponse)?.statusCode == 200,
            let source = CGImageSourceCreateWithData(data as CFData, nil) else { return }
      let options: [CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                                    kCGImageSourceThumbnailMaxPixelSize:180,
                                    kCGImageSourceShouldCacheImmediately:true]
      guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return }
      let item = UIImage(cgImage:cg)
      DispatchQueue.main.async {
        guard let self, self.key == raw else { return }
        Self.cache.setObject(item, forKey:raw as NSString, cost:cg.bytesPerRow * cg.height)
        self.image.image = item
        self.fallback.isHidden = true
      }
    }
    task?.resume()
  }
}

final class ComposerEmotes: UIView, UICollectionViewDelegateFlowLayout, UICollectionViewDataSource {
  private let groups = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewFlowLayout())
  private let grid = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewFlowLayout())
  private let status = UIButton(type: .system)
  private let foreground: UIColor
  private let accent: UIColor
  private let session: URLSession
  private var data = [PlayerMap]()
  private var items = [PlayerMap]()
  private var page = 0
  private var loading = false
  var request: (() -> Void)?
  var select: ((PlayerMap) -> Void)?

  init(foreground: UIColor, accent: UIColor) {
    self.foreground = foreground
    self.accent = accent
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 10
    config.httpMaximumConnectionsPerHost = 4
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    session = URLSession(configuration:config)
    super.init(frame: .zero)
    for view in [groups,grid] {
      view.register(EmoteCell.self, forCellWithReuseIdentifier:"image")
      view.backgroundColor = .clear
      view.dataSource = self
      view.delegate = self
      view.contentInset = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
      addSubview(view)
    }
    (groups.collectionViewLayout as? UICollectionViewFlowLayout)?.scrollDirection = .horizontal
    status.tintColor = accent
    status.addTarget(self, action: #selector(load), for:.touchUpInside)
    addSubview(status)
  }
  required init?(coder: NSCoder) { nil }
  deinit { session.invalidateAndCancel() }
  override func layoutSubviews() {
    super.layoutSubviews()
    groups.frame = CGRect(x:0, y:0, width:bounds.width, height:min(44,bounds.height))
    grid.frame = CGRect(x:0, y:44, width:bounds.width, height:max(0,bounds.height - 44))
    status.frame = bounds
  }

  @objc func load() {
    guard !loading && data.isEmpty else { return }
    loading = true
    status.setTitle("正在加载表情", for:.normal)
    request?()
  }

  func show(_ values: [PlayerMap]) {
    loading = false
    data = values
    status.isHidden = !values.isEmpty
    if values.isEmpty { status.setTitle("点击重新加载", for:.normal) }
    showPage(0)
  }

  private func showPage(_ index: Int) {
    page = index
    items = data.indices.contains(index) ? data[index]["items"] as? [PlayerMap] ?? [] : []
    grid.setContentOffset(.zero, animated:false)
    groups.reloadData()
    grid.reloadData()
    grid.collectionViewLayout.invalidateLayout()
  }

  func collectionView(_ view: UICollectionView, numberOfItemsInSection section:Int) -> Int {
    view === groups ? data.count : items.count
  }
  func collectionView(_ view:UICollectionView, cellForItemAt index:IndexPath) -> UICollectionViewCell {
    let cell = view.dequeueReusableCell(withReuseIdentifier: "image", for:index) as! EmoteCell
    let tab = view === groups
    let item = tab ? data[index.item] : items[index.item]
    cell.configure(item.string(tab ? "cover" : "url"),
                   title: tab ? "表情 \(index.item + 1)" : item.string("title"),
                   tint:foreground, session:session)
    cell.contentView.backgroundColor = tab && index.item == page ? accent.withAlphaComponent(0.22) : .clear
    return cell
  }
  func collectionView(_ view: UICollectionView, layout: UICollectionViewLayout,
                      sizeForItemAt index: IndexPath) -> CGSize {
    guard view === grid else { return CGSize(width:38,height:min(38,max(1,view.bounds.height))) }
    let item = items[index.item]
    let w = min(132,max(40,item.value("width") * 0.5))
    let h = min(132,max(40,item.value("height") * 0.5))
    return CGSize(width:min(CGFloat(w),max(1,view.bounds.width - 24)),height:CGFloat(h))
  }
  func collectionView(_ view: UICollectionView, didSelectItemAt index: IndexPath) {
    if view === groups { showPage(index.item) }
    else if items.indices.contains(index.item) { select?(items[index.item]) }
  }
}
#endif
