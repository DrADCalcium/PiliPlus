#if os(iOS)
import UIKit

/// Scoped to one PlayerPanel. Tabs, visual order and scroll positions are
/// local. Changing playback order is a distinct command to the page.
final class PlayerLibrary: NSObject, UITableViewDataSource, UITableViewDelegate {
  private let options: PlayerMap
  private let table: UITableView
  private let toolbar = UIScrollView()
  private let strip = UIScrollView()
  private let load = UIButton(type: .system)
  private var tabs: [PlayerMap]
  private let tools: [PlayerMap]
  private let icons: PlayerMap
  private var page = 0
  private let active: Int
  private var revision = 0
  private var loading = false
  private var downloads: PlayerDownloadBar?
  private var rank: Bool { options.string("kind") == "rank" }
  private var notes: Bool { options.string("kind") == "notes" }
  private let write = UIButton(type: .system)
  private let empty = UIButton(type: .system)
  private var pending = Set<Int>()
  private var tabVersions = [Int: Int]()
  private var fetchingNext = Set<Int>()
  private var attempted = Set<Int>()
  private var autoNext = true
  private var reversed = Set<Int>()
  private var offsets = [Int: CGFloat]()
  private var pager: PlayerTabs?
  private var previewPage = 0
  private var previewItems = [PlayerMap]()
  private var items = [PlayerMap]()
  private var controls = [UIButton]()
  private let foreground: UIColor
  private let accent: UIColor
  private let update: (PlayerMap) -> Void
  var finish: ((PlayerMap) -> Void)?
  private var sorted: Bool { reversed.contains(page) }

  init(options: PlayerMap, table: UITableView, box: UIView, update: @escaping (PlayerMap) -> Void) {
    self.table = table
    self.options = options
    self.update = update
    let groups = options["tabs"] as? [PlayerMap] ?? []
    tabs = groups
    active = min(max(0,groups.count - 1), max(0, options["current"] as? Int ?? 0))
    tools = options["tools"] as? [PlayerMap] ?? []
    icons = options["icons"] as? PlayerMap ?? [:]
    accent = options.color("accent", .systemBlue)
    foreground = options.color("foreground", .label)
    super.init()
    table.dataSource = self
    table.delegate = self
    table.accessibilityIdentifier = "player.library"
    table.estimatedRowHeight = 0
    table.register(PlayerLibraryCell.self, forCellReuseIdentifier: "media")
    for view in [toolbar,strip] {
      view.showsHorizontalScrollIndicator = false
      box.addSubview(view)
    }
    for tag in 0..<(tools.count + 4) {
      let button = UIButton(type: .custom)
      button.tag = tag
      button.addTarget(self, action: #selector(control(_:)), for: .touchUpInside)
      controls.append(button)
      toolbar.addSubview(button)
    }
    if groups.count > 1 {
      let pager = PlayerTabs(strip: strip, table: table, groups: groups, rank: rank,
                             accent: accent, foreground: foreground, theme: options["theme"] as? PlayerMap ?? [:])
      pager.prepare = { [weak self] index in self?.preview(index) }
      pager.commit = { [weak self] index in self?.select(index) }
      self.pager = pager
    }
    if options.flag("load") {
      load.frame = CGRect(x: 0,y: 0,width: 200,height: 46)
      load.tintColor = accent
      load.setTitle("加载更多", for: .normal)
      load.addTarget(self, action: #selector(nextPage), for: .touchUpInside)
      table.tableFooterView = load
      if options.flag("previous") {
        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(previousPage), for: .valueChanged)
        table.refreshControl = refresh
      }
    }
    if notes || rank {
      toolbar.isHidden = rank
      table.register(PlayerAuthorCell.self, forCellReuseIdentifier: "author")
      let refresh = UIRefreshControl()
      refresh.addTarget(self, action: #selector(reloadSection), for: .valueChanged)
      table.refreshControl = refresh
      empty.addTarget(self, action: #selector(reloadSection), for: .touchUpInside)
      empty.tintColor = foreground.withAlphaComponent(0.62)
      empty.titleLabel?.font = .systemFont(ofSize: 14)
      table.backgroundView = empty
      if rank {
        load.frame = CGRect(x: 0,y: 0,width: 200,height: 46)
        load.tintColor = accent
        load.addTarget(self, action: #selector(nextPage), for: .touchUpInside)
      } else if tools.count > 1 {
        write.setTitle(tools[1].string("label"), for: .normal)
        write.tag = 5
        write.tintColor = accent
        write.backgroundColor = accent.withAlphaComponent(0.13)
        write.layer.cornerRadius = 6
        write.addTarget(self, action: #selector(control(_:)), for: .touchUpInside)
        box.addSubview(write)
      }
    }
    if let values = options["downloads"] as? PlayerMap {
      toolbar.isHidden = true
      strip.isHidden = true
      downloads = PlayerDownloadBar(box: box, values: values, tools: tools,
        foreground: foreground, accent: accent, update: update, tool: { [weak self] index in
          self?.finish?(["revision":0,"phase":"tool","index":index])
        })
    }
    select(active, initial: true)
  }

  func layout(in box: CGRect, title: UILabel) {
    if let downloads {
      title.isHidden = true
      downloads.layout(box, table: table)
      return
    }
    let w = box.width
    let width = min(max(36,title.intrinsicContentSize.width),max(36,w * 0.32))
    title.frame.size.width = width
    toolbar.frame = CGRect(x: width + 18, y: 0, width: max(1,w - width - 64), height: 45)
    let top: CGFloat = rank ? 0 : 45
    let h = pager?.height ?? 0
    if rank { toolbar.isHidden = true }
    pager?.layout(width: w, y: top)
    let footer: CGFloat = write.superview == nil ? 0 : 48
    write.frame = CGRect(x: 12,y: box.height - 42,width: max(1,w - 24),height: 36)
    let frame = CGRect(x: 0,y: top + h,width: w,height: max(1,box.height - h - top - footer))
    if table.bounds.size != frame.size {
      pager?.reset()
      table.frame = frame
    }
  }

  func start() {
    pager?.show(page)
    if rank { fetchSection(next: false) }
    if notes { renderStatus() }
    jump(to: currentRow(), animated: false)
  }

  private func renderControls() {
    let names = ["top","bottom","here",sorted ? "desc" : "asc"]
    let labels = ["跳至顶部","跳至底部","跳至当前",sorted ? "顺序" : "倒序"]
    var x: CGFloat = 0
    for (i,button) in controls.enumerated() {
      let glyph: PlayerMap
      let label: String
      if i < 4 {
        button.isHidden = notes || rank || (i == 3 && !options.flag("sortable"))
        glyph = icons[names[i]] as? PlayerMap ?? [:]
        label = labels[i]
      } else {
        glyph = tools[i-4]
        label = glyph.string("label")
        button.isHidden = (notes && i != 4) || (glyph.flag("activeOnly") && page != active)
      }
      guard !button.isHidden else { continue }
      let text = UILabel()
      let ok = PlayerIcons.apply(glyph, to: text)
      button.accessibilityLabel = label
      button.titleLabel?.font = text.font
      button.titleLabel?.adjustsFontSizeToFitWidth = true
      button.setTitle(ok ? text.text : label, for: .normal)
      button.setTitleColor(glyph.flag("selected") ? accent : foreground, for: .normal)
      button.isEnabled = glyph["enabled"] as? Bool != false
      button.frame = CGRect(x: x,y: 0,width: 38,height: 45)
      x += 38
    }
    toolbar.contentSize = CGSize(width: x, height: 45)
  }
  private func currentRow() -> Int {
    let source = items.firstIndex { $0.flag("current") } ?? 0
    return originalIndex(source)
  }
  private func originalIndex(_ i: Int) -> Int { sorted ? items.count - 1 - i : i }

  @objc private func control(_ sender: UIButton) {
    switch sender.tag {
    case 0: jump(to: 0)
    case 1: jump(to: items.count - 1)
    case 2:
      if page != active { select(active) }
      jump(to: currentRow())
    case 3:
      if sorted { reversed.remove(page) } else { reversed.insert(page) }
      renderControls()
      table.reloadData()
      jump(to: currentRow(), animated: false)
    default: finish?(["revision":revision, "phase":"tool", "index":sender.tag-4])
    }
  }

  private func jump(to index: Int, animated: Bool = true) {
    guard items.indices.contains(index) else { return }
    table.scrollToRow(at: IndexPath(row: index,section: 0), at: .middle, animated: animated)
  }

  private func preview(_ index: Int) -> UITableView? {
    guard tabs.indices.contains(index) else { return nil }
    previewPage = index
    previewItems = tabs[index]["items"] as? [PlayerMap] ?? []
    let view = UITableView(frame: table.frame, style: .plain)
    view.backgroundColor = .clear
    view.separatorStyle = .none
    view.estimatedRowHeight = 0
    view.isUserInteractionEnabled = false
    view.accessibilityElementsHidden = true
    view.contentInsetAdjustmentBehavior = .never
    view.register(PlayerLibraryCell.self, forCellReuseIdentifier: "media")
    if rank || notes { view.register(PlayerAuthorCell.self, forCellReuseIdentifier: "author") }
    view.dataSource = self
    view.delegate = self
    view.reloadData()
    view.layoutIfNeeded()
    view.contentOffset.y = max(0, min(offsets[index] ?? 0, view.contentSize.height - view.bounds.height))
    return view
  }

  #if targetEnvironment(simulator)
  func tabSample(_ values: PlayerMap) -> PlayerMap {
    if let y = values["offset"] as? NSNumber {
      table.contentOffset.y = CGFloat(y.doubleValue)
    }
    if let next = values["page"] as? Int { pager?.move(to: next) }
    return ["page": page, "height": Double(strip.bounds.height), "items": items.count,
            "offset": Double(table.contentOffset.y)]
  }
  #endif

  private func select(_ index: Int, initial: Bool = false) {
    guard tabs.indices.contains(index) else { return }
    if !initial { offsets[page] = table.contentOffset.y }
    page = index
    items = tabs[page]["items"] as? [PlayerMap] ?? []
    pager?.show(page)
    renderControls()
    if initial { return }
    if rank {
      table.refreshControl?.endRefreshing()
      if !attempted.contains(page) { fetchSection(next: false) }
      renderStatus()
    }
    table.reloadData()
    table.layoutIfNeeded()
    table.contentOffset.y = max(0,min(offsets[page] ?? 0, table.contentSize.height - table.bounds.height))
  }

  @objc private func previousPage() { request("previous") }
  @objc private func nextPage() {
    if rank { fetchSection(next: true) } else { request("next") }
  }

  @objc private func reloadSection() {
    if rank {
      fetchSection(next: false)
    } else if notes {
      table.refreshControl?.endRefreshing()
      finish?(["revision":revision, "phase":"tool", "index":0])
    }
  }

  private func renderStatus() {
    empty.isHidden = !items.isEmpty
    let busy = pending.contains(page)
    empty.setTitle(busy ? "加载中" : "暂无数据，点击刷新", for: .normal)
    empty.isEnabled = !busy
    if rank {
      load.setTitle(busy ? "加载中" : "加载更多", for: .normal)
      table.tableFooterView = tabs[page].flag("more") ? load : nil
    }
  }

  private func fetchSection(next: Bool) {
    guard rank, options.flag("lazy"), tabs.indices.contains(page),
          !next || tabs[page].flag("more"), pending.insert(page).inserted else { return }
    if next { fetchingNext.insert(page) }
    attempted.insert(page)
    renderStatus()
    update(["library":"section","index":page,"sectionVersion":tabVersions[page] ?? 0,"next":next])
  }
  private func request(_ action: String) {
    guard options.flag("load"), !loading else { return }
    loading = true
    load.setTitle("加载中", for: .normal)
    update(["library":action, "revision":revision])
  }

  func refresh(_ data: PlayerMap) {
    if rank {
      guard data["request"] as? Int == options["request"] as? Int,
            let index = data["section"] as? Int, tabs.indices.contains(index),
            let version = data["sectionVersion"] as? Int,
            let tab = data["tab"] as? PlayerMap, pending.remove(index) != nil else { return }
      let append = fetchingNext.remove(index) != nil
      tabVersions[index] = version
      tabs[index] = tab
      if !append && !data.flag("failed") { offsets[index] = 0 }
      guard index == page else { return }
      table.refreshControl?.endRefreshing()
      items = tab["items"] as? [PlayerMap] ?? []
      table.reloadData()
      if !append && !data.flag("failed") { table.contentOffset = .zero }
      renderStatus()
      return
    }
    if let downloads {
      guard data["request"] as? Int == options["request"] as? Int else { return }
      if let config = data["downloads"] as? PlayerMap { downloads.configure(config) }
      if let index = data["index"] as? Int, items.indices.contains(index),
         let entry = data["entry"] as? PlayerMap {
        items[index] = entry
        table.reloadRows(at: [IndexPath(row:index,section:0)], with:.none)
      }
      return
    }
    guard loading, data["request"] as? Int == options["request"] as? Int,
          let version = data["revision"] as? Int, version == revision || version == revision + 1 else { return }
    loading = false
    table.refreshControl?.endRefreshing()
    load.setTitle("加载更多", for: .normal)
    guard version > revision, let tab = data["tab"] as? PlayerMap, tabs.count == 1 else {
      autoNext = false
      return
    }
    autoNext = true
    revision = version
    tabs[0] = tab
    items = tab["items"] as? [PlayerMap] ?? []
    let inserted = data["inserted"] as? Int ?? 0
    let offset = max(0,table.contentOffset.y)
    table.reloadData()
    table.layoutIfNeeded()
    if inserted > 0 && items.indices.contains(inserted) {
      table.contentOffset.y = offset + table.rectForRow(at: IndexPath(row: inserted, section: 0)).minY
    }
  }

  func scrollViewDidScroll(_ view: UIScrollView) {
    guard view === table else { return }
    if (options.flag("load") || rank), autoNext, view.isDragging || view.isDecelerating,
       view.contentOffset.y > 0, view.bounds.maxY > view.contentSize.height - 90 { nextPage() }
  }

  private func entry(_ view: UITableView, at path: IndexPath) -> (Int, PlayerMap) {
    if view === table {
      let index = originalIndex(path.row)
      return (index, items[index])
    }
    let index = reversed.contains(previewPage) ? previewItems.count - 1 - path.row : path.row
    return (index, previewItems[index])
  }

  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    tableView === table ? items.count : previewItems.count
  }
  func tableView(_ tableView: UITableView, heightForRowAt path: IndexPath) -> CGFloat {
    if rank { return 60 }
    let (_, item) = entry(tableView, at: path)
    if notes { return PlayerAuthorCell.height(item, width: tableView.bounds.width) }
    return (item["parts"] as? [PlayerMap])?.isEmpty == false ? 165 : 110
  }
  func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
    let (index, row) = entry(tableView, at: path)
    if rank || notes {
      let author = tableView.dequeueReusableCell(withIdentifier: "author", for: path) as! PlayerAuthorCell
      author.show(row, rank: rank, index: index, foreground: foreground, accent: accent)
      guard tableView === table else { return author }
      let tab = page, version = revision
      author.showAuthor = { [weak self] in
        guard let self, self.page == tab, self.revision == version, row.flag("hold") else { return }
        self.finish?(["revision":version,"tab":tab,"index":index,"phase":"hold"])
      }
      return author
    }
    let cell = tableView.dequeueReusableCell(withIdentifier: "media", for: path) as! PlayerLibraryCell
    cell.show(row, accent: accent, foreground: foreground)
    guard tableView === table else { return cell }
    let tab = page, version = revision
    cell.choose = { [weak self] phase, part in
      guard let self, self.page == tab, self.revision == version,
            phase == "part" || row.flag(phase) else { return }
      if self.downloads != nil && phase == "part" {
        self.update(["library":"download","index":index,"part":part,"action":phase])
      } else {
        self.finish?(["revision":version,"tab":tab,"index":index,"part":part,"phase":phase])
      }
    }
    return cell
  }
  func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
    guard tableView === table, items.indices.contains(path.row) else { return }
    let index = originalIndex(path.row)
    if items[index].flag("enabled") {
      if downloads != nil { update(["library":"download","index":index,"action":"open"]) }
      else {
        finish?(["revision":revision,"tab":page,"index":index,"phase":"open",
                 "sectionVersion":tabVersions[page] ?? 0])
      }
    }
  }
}
#endif
