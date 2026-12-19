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
  private var autoNext = true
  private var reversed = Set<Int>()
  private var offsets = [Int: CGFloat]()
  private var tabButtons = [UIButton]()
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
    var x: CGFloat = 8
    if groups.count > 1 {
      for (i, tab) in groups.enumerated() {
        let button = UIButton(type: .system)
        button.tag = i
        button.setTitle(tab.string("title"), for: .normal)
        button.addTarget(self, action: #selector(switchTab(_:)), for: .touchUpInside)
        let w = min(200,max(56,button.intrinsicContentSize.width + 24))
        button.frame = CGRect(x: x,y: 0,width: w,height: 42)
        x += w
        strip.addSubview(button)
        tabButtons.append(button)
      }
    }
    strip.contentSize = CGSize(width: x + 8,height: 42)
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
    select(active, initial: true)
  }

  func layout(in box: CGRect, title: UILabel) {
    let w = box.width
    let width = min(max(36,title.intrinsicContentSize.width),max(36,w * 0.32))
    title.frame.size.width = width
    toolbar.frame = CGRect(x: width + 18, y: 0, width: max(1,w - width - 64), height: 45)
    let h: CGFloat = tabs.count > 1 ? 42 : 0
    strip.frame = CGRect(x: 0,y: 45,width: w,height: h)
    table.frame = CGRect(x: 0,y: 45 + h,width: w,height: max(1,box.height - h - 45))
  }

  func start() {
    if tabButtons.indices.contains(page) {
      strip.scrollRectToVisible(tabButtons[page].frame, animated: false)
    }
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
        button.isHidden = i == 3 && !options.flag("sortable")
        glyph = icons[names[i]] as? PlayerMap ?? [:]
        label = labels[i]
      } else {
        glyph = tools[i-4]
        label = glyph.string("label")
        button.isHidden = glyph.flag("activeOnly") && page != active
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

  @objc private func switchTab(_ sender: UIButton) {
    if page != sender.tag { select(sender.tag) }
  }

  private func select(_ index: Int, initial: Bool = false) {
    guard tabs.indices.contains(index) else { return }
    if !initial { offsets[page] = table.contentOffset.y }
    page = index
    items = tabs[page]["items"] as? [PlayerMap] ?? []
    for (i,button) in tabButtons.enumerated() {
      button.setTitleColor(i == page ? accent : foreground, for: .normal)
    }
    renderControls()
    if initial { return }
    if tabButtons.indices.contains(page) { strip.scrollRectToVisible(tabButtons[page].frame, animated: true) }
    table.reloadData()
    table.layoutIfNeeded()
    table.contentOffset.y = max(0,min(offsets[page] ?? 0, table.contentSize.height - table.bounds.height))
  }

  @objc private func previousPage() { request("previous") }
  @objc private func nextPage() { request("next") }
  private func request(_ action: String) {
    guard options.flag("load"), !loading else { return }
    loading = true
    load.setTitle("加载中", for: .normal)
    update(["library":action, "revision":revision])
  }

  func refresh(_ data: PlayerMap) {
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
    if options.flag("load"), autoNext, view.isDragging || view.isDecelerating,
       view.contentOffset.y > 0, view.bounds.maxY > view.contentSize.height - 90 { nextPage() }
  }

  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }
  func tableView(_ tableView: UITableView, heightForRowAt path: IndexPath) -> CGFloat {
    let item = items[originalIndex(path.row)]
    return (item["parts"] as? [PlayerMap])?.isEmpty == false ? 165 : 110
  }
  func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: "media", for: path) as! PlayerLibraryCell
    let index = originalIndex(path.row)
    let row = items[index]
    cell.show(row, accent: accent, foreground: foreground)
    let tab = page, version = revision
    cell.choose = { [weak self] phase, part in
      guard let self, self.page == tab, self.revision == version,
            phase == "part" || row.flag(phase) else { return }
      self.finish?(["revision":version,"tab":tab,"index":index,"part":part,"phase":phase])
    }
    return cell
  }
  func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
    let index = originalIndex(path.row)
    if items[index].flag("enabled") {
      finish?(["revision":revision,"tab":page,"index":index,"phase":"open"])
    }
  }
}
#endif
