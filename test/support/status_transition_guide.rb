require "base64"
require "cgi"
require "fileutils"
require "json"

module StatusTransitionGuide
  REPORT_DIR = Rails.root.join("docs", "status_transitions")
  SCREENSHOTS_DIR = REPORT_DIR.join("screenshots")
  DATA_DIR = REPORT_DIR.join("data")
  HTML_PATH = REPORT_DIR.join("index.html")
  MARKDOWN_PATH = REPORT_DIR.join("README.md")
  LOCK_PATH = Rails.root.join("tmp", "status_transition_guide.lock")

  FLOW_OVERVIEW = [
    {
      number: "①",
      name: "予約なし（手動公開）",
      condition: "「予約せず保存」で作成、または予約中から「今すぐ X に投稿」",
      steps: "下書き → 投稿済み（2ステップ）",
      failure: "投稿失敗（送信エラー時）／ 編集保存で下書き復帰"
    },
    {
      number: "②",
      name: "時間指定で自動公開",
      condition: "予約日時を指定し、レビュー条件チェックをオフ",
      steps: "下書き → 予約中 → 投稿済み（3ステップ）",
      failure: "予約取消で下書き（①）へ復帰 ／ 送信エラー時は投稿失敗"
    },
    {
      number: "③",
      name: "レビュー付き予約（NGなしで自動公開）",
      condition: "予約日時を指定し、「時間がきたとき、レビューOKなら投稿」をオン",
      steps: "下書き → レビュー・予約中 → 投稿済み（3ステップ）",
      failure: "NGありで時刻到来すると時間切れ ／ 本文修正・再予約でNG自動解除"
    }
  ].freeze

  class << self
    def ensure_directories!
      FileUtils.mkdir_p(SCREENSHOTS_DIR)
      FileUtils.mkdir_p(DATA_DIR)
    end

    def write_section(section_data)
      ensure_directories!
      with_lock do
        path = DATA_DIR.join("#{section_data.fetch(:id)}.json")
        File.write(path, JSON.pretty_generate(section_data))
        rebuild_outputs!
      end
    end

    def rebuild_outputs!
      ensure_directories!
      sections = Dir.glob(DATA_DIR.join("*.json")).sort.map do |file|
        JSON.parse(File.read(file), symbolize_names: true)
      end
      sections.sort_by! { |section| section[:id].to_s }
      File.write(HTML_PATH, HtmlBuilder.new(sections).render)
      File.write(MARKDOWN_PATH, MarkdownBuilder.new(sections).render)
      HTML_PATH
    end

    private

    def with_lock
      ensure_directories!
      FileUtils.mkdir_p(LOCK_PATH.dirname)
      File.open(LOCK_PATH, File::CREAT | File::RDWR) do |lock|
        lock.flock(File::LOCK_EX)
        yield
      ensure
        lock.flock(File::LOCK_UN)
      end
    end
  end

  module TestHelpers
    def start_guide_section(id:, title:, flow_badge:, summary:, transition_pattern:)
      StatusTransitionGuide.ensure_directories!
      @current_guide_section = {
        id: id,
        title: title,
        flow_badge: flow_badge,
        summary: summary,
        transition_pattern: transition_pattern,
        recorded_at: Time.current.in_time_zone("Asia/Tokyo").strftime("%Y-%m-%d %H:%M:%S %Z"),
        steps: []
      }
    end

    def capture_transition(filename:, title:, status_label:, from_status: nil, actor:, trigger:, selector:, checks: [], note: nil, padding: 10, scale: 2)
      raise "start_guide_section must be called before capture_transition" unless @current_guide_section

      wait_for_render_ready
      step_number = @current_guide_section[:steps].size + 1
      step_id = format("%s-%02d", @current_guide_section[:id], step_number)
      screenshot_path = StatusTransitionGuide::SCREENSHOTS_DIR.join(filename)

      save_clipped_screenshot(screenshot_path, selector: selector, padding: padding, scale: scale)

      @current_guide_section[:steps] << {
        step_id: step_id,
        number: step_number,
        title: title,
        from_status: from_status,
        status_label: status_label,
        actor: actor,
        trigger: trigger,
        checks: Array(checks),
        note: note,
        filename: filename,
        screenshot: "screenshots/#{filename}"
      }
    end

    def finish_guide_section!
      raise "start_guide_section must be called before finish_guide_section!" unless @current_guide_section

      StatusTransitionGuide.write_section(@current_guide_section)
      @current_guide_section = nil
    end

    private

    def wait_for_render_ready
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 2.0
      loop do
        ready = page.evaluate_script("Array.from(document.images).every(img => img.complete) && (!document.fonts || document.fonts.status === 'loaded')")
        break if ready
        break if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline

        sleep 0.05
      end
    rescue StandardError
      nil
    end

    def save_clipped_screenshot(path, selector:, padding:, scale:)
      page.execute_script("window.scrollTo(0, 0)")
      metrics = page.evaluate_script(<<~JS.strip, selector, padding)
        ((selector, padding) => {
          const el = document.querySelector(selector);
          if (!el) return null;
          const rect = el.getBoundingClientRect();
          const docWidth = document.documentElement.scrollWidth;
          const docHeight = document.documentElement.scrollHeight;
          const x = Math.max(0, rect.left + window.scrollX - padding);
          const y = Math.max(0, rect.top + window.scrollY - padding);
          const right = Math.min(docWidth, rect.right + window.scrollX + padding);
          const bottom = Math.min(docHeight, rect.bottom + window.scrollY + padding);
          return {
            x: Math.round(x),
            y: Math.round(y),
            width: Math.max(1, Math.round(right - x)),
            height: Math.max(1, Math.round(bottom - y))
          };
        })(arguments[0], arguments[1])
      JS
      raise "Screenshot target not found for selector: #{selector}" unless metrics

      result = page.driver.browser.execute_cdp(
        "Page.captureScreenshot",
        format: "png",
        fromSurface: true,
        captureBeyondViewport: true,
        clip: {
          x: metrics.fetch("x"),
          y: metrics.fetch("y"),
          width: metrics.fetch("width"),
          height: metrics.fetch("height"),
          scale: scale
        }
      )
      File.binwrite(path, Base64.decode64(result.fetch("data")))
    end
  end

  class MarkdownBuilder
    def initialize(sections)
      @sections = sections
    end

    def render
      lines = []
      lines << "# 投稿ステータス遷移ガイド（E2E スクリーンショット集）"
      lines << ""
      lines << "原稿の公開設定ごとに変化するステータス進捗トラッカーと各状態の表示を、Headless Chrome 上の E2E 自動テスト（`test/system/post_status_transitions_test.rb`）で実画面操作しながら自動撮影したマニュアル用リファレンスです。"
      lines << ""
      lines << "- ブラウザで拡大閲覧・遷移図を確認する場合は [`index.html`](./index.html) を開いてください。"
      lines << "- 各画像は `screenshots/` 配下に Retina 2x 解像度で保存されており、そのままマニュアルへ貼付できます。"
      lines << ""
      lines << "## 公開設定ごとの 3 つのフロー"
      lines << ""
      lines << "| フロー | 対象となる設定 | 進捗ステップ | 取消・異常系 |"
      lines << "| :--- | :--- | :--- | :--- |"
      FLOW_OVERVIEW.each do |flow|
        lines << "| **#{flow[:number]} #{flow[:name]}** | #{flow[:condition]} | #{flow[:steps]} | #{flow[:failure]} |"
      end
      lines << ""

      @sections.each do |section|
        lines << "---"
        lines << ""
        lines << "## #{section[:id]}: #{section[:title]}"
        lines << ""
        lines << section[:summary]
        lines << ""
        lines << "- **フロー種別**: #{section[:flow_badge]}"
        lines << "- **主な遷移**: #{section[:transition_pattern]}"
        lines << ""

        section[:steps].each do |step|
          transition = step[:from_status].present? ? "#{step[:from_status]} → **#{step[:status_label]}**" : "**#{step[:status_label]}**"
          lines << "### #{step[:step_id]} #{step[:title]}"
          lines << ""
          lines << "- **状態**: #{transition}"
          lines << "- **操作 / きっかけ**: #{step[:trigger]}（#{step[:actor]}）"
          if Array(step[:checks]).any?
            lines << "- **確認ポイント**:"
            step[:checks].each { |check| lines << "  - #{check}" }
          end
          lines << "- **補足**: #{step[:note]}" if step[:note].present?
          lines << ""
          lines << "![#{step[:step_id]} #{step[:title]}](#{step[:screenshot]})"
          lines << ""
        end
      end

      lines << "---"
      lines << ""
      lines << "## スクリーンショットの再生成コマンド"
      lines << ""
      lines << "UI や文言を変更したあとは、以下のコマンドで全スクリーンショット・HTML ガイド・本 Markdown を最新化できます。"
      lines << ""
      lines << "```sh"
      lines << "bin/rails test test/system/post_status_transitions_test.rb"
      lines << "```"
      lines << ""
      lines.join("\n")
    end
  end

  class HtmlBuilder
    def initialize(sections)
      @sections = sections
    end

    def render
      total_steps = @sections.sum { |section| section[:steps].size }
      generated_at = Time.current.in_time_zone("Asia/Tokyo").strftime("%Y-%m-%d %H:%M:%S JST")

      <<~HTML
        <!DOCTYPE html>
        <html lang="ja">
        <head>
          <meta charset="UTF-8">
          <meta name="viewport" content="width=device-width, initial-scale=1.0">
          <title>tewaketter 投稿ステータス遷移ガイド（E2E スクリーンショット集）</title>
          <style>
            :root {
              --bg: #f8fafc;
              --surface: #ffffff;
              --border: #e2e8f0;
              --border-strong: #cbd5e1;
              --text: #0f172a;
              --muted: #475569;
              --subtle: #64748b;
              --primary: #2563eb;
              --primary-soft: #eff6ff;
              --indigo: #4338ca;
              --indigo-soft: #eef2ff;
              --emerald: #047857;
              --emerald-soft: #ecfdf5;
              --amber: #b45309;
              --amber-soft: #fffbeb;
              --orange: #c2410c;
              --orange-soft: #fff7ed;
              --red: #b91c1c;
              --red-soft: #fef2f2;
              --slate-soft: #f1f5f9;
              --shadow-sm: 0 1px 2px rgba(15, 23, 42, 0.06);
              --shadow-md: 0 4px 14px rgba(15, 23, 42, 0.08);
            }
            * { box-sizing: border-box; }
            html { scroll-behavior: smooth; }
            body {
              margin: 0;
              font-family: -apple-system, BlinkMacSystemFont, "Hiragino Sans", "Hiragino Kaku Gothic ProN", "Yu Gothic", "Segoe UI", sans-serif;
              background: var(--bg);
              color: var(--text);
              line-height: 1.6;
            }
            .layout {
              display: grid;
              grid-template-columns: 280px minmax(0, 1fr);
              min-height: 100vh;
            }
            .sidebar {
              position: sticky;
              top: 0;
              height: 100vh;
              overflow-y: auto;
              background: var(--surface);
              border-right: 1px solid var(--border);
              padding: 24px 18px;
            }
            .brand {
              font-size: 18px;
              font-weight: 800;
              color: var(--primary);
              margin: 0 0 4px;
            }
            .brand-sub {
              font-size: 12px;
              color: var(--subtle);
              margin: 0 0 20px;
            }
            .nav-heading {
              font-size: 11px;
              font-weight: 700;
              text-transform: uppercase;
              letter-spacing: 0.06em;
              color: var(--subtle);
              margin: 18px 0 8px;
            }
            .nav-list {
              list-style: none;
              margin: 0;
              padding: 0;
              display: flex;
              flex-direction: column;
              gap: 6px;
            }
            .nav-link {
              display: flex;
              align-items: flex-start;
              justify-content: space-between;
              gap: 8px;
              padding: 9px 10px;
              border-radius: 8px;
              text-decoration: none;
              color: var(--text);
              font-size: 13px;
              border: 1px solid transparent;
            }
            .nav-link:hover {
              background: var(--primary-soft);
              border-color: #bfdbfe;
            }
            .nav-id {
              font-weight: 700;
              color: var(--primary);
              display: block;
              font-size: 12px;
            }
            .nav-title {
              display: block;
              font-size: 12px;
              color: var(--muted);
              line-height: 1.35;
            }
            .count-pill {
              flex-shrink: 0;
              background: var(--slate-soft);
              color: var(--muted);
              border-radius: 999px;
              padding: 2px 8px;
              font-size: 11px;
              font-weight: 700;
            }
            .main {
              padding: 32px 40px 80px;
              max-width: 1220px;
              width: 100%;
            }
            .hero {
              background: linear-gradient(135deg, #1e3a8a 0%, #0f172a 100%);
              color: #ffffff;
              border-radius: 16px;
              padding: 28px 32px;
              box-shadow: var(--shadow-md);
            }
            .hero h1 {
              margin: 0 0 8px;
              font-size: 25px;
              letter-spacing: -0.02em;
            }
            .hero p {
              margin: 0;
              color: #cbd5e1;
              font-size: 14px;
            }
            .stats {
              margin-top: 20px;
              display: grid;
              grid-template-columns: repeat(auto-fit, minmax(170px, 1fr));
              gap: 12px;
            }
            .stat-card {
              background: rgba(255, 255, 255, 0.1);
              border: 1px solid rgba(255, 255, 255, 0.16);
              border-radius: 12px;
              padding: 12px 16px;
            }
            .stat-label {
              font-size: 11px;
              color: #cbd5e1;
              display: block;
            }
            .stat-value {
              font-size: 18px;
              font-weight: 800;
              margin-top: 2px;
              display: block;
            }
            .overview-grid {
              margin-top: 24px;
              display: grid;
              grid-template-columns: repeat(3, minmax(0, 1fr));
              gap: 14px;
            }
            .overview-card {
              background: var(--surface);
              border: 1px solid var(--border);
              border-radius: 12px;
              padding: 16px 18px;
              box-shadow: var(--shadow-sm);
            }
            .overview-card h3 {
              margin: 0 0 8px;
              font-size: 15px;
              color: var(--text);
            }
            .overview-card p {
              margin: 4px 0;
              font-size: 12.5px;
              color: var(--muted);
            }
            .overview-steps {
              margin-top: 10px;
              padding: 6px 10px;
              border-radius: 8px;
              background: var(--slate-soft);
              font-size: 12px;
              font-weight: 700;
              color: var(--text);
            }
            .guide-section {
              margin-top: 36px;
              background: var(--surface);
              border: 1px solid var(--border);
              border-radius: 16px;
              box-shadow: var(--shadow-sm);
              overflow: hidden;
            }
            .section-header {
              padding: 22px 28px;
              border-bottom: 1px solid var(--border);
              background: linear-gradient(180deg, #ffffff 0%, #f8fafc 100%);
            }
            .section-top {
              display: flex;
              flex-wrap: wrap;
              align-items: center;
              gap: 10px;
              margin-bottom: 8px;
            }
            .section-id {
              background: var(--primary);
              color: #ffffff;
              font-weight: 800;
              font-size: 12px;
              padding: 3px 10px;
              border-radius: 999px;
            }
            .flow-pill {
              background: var(--indigo-soft);
              color: var(--indigo);
              font-size: 12px;
              font-weight: 700;
              padding: 3px 10px;
              border-radius: 999px;
            }
            .section-header h2 {
              margin: 0 0 6px;
              font-size: 20px;
            }
            .section-summary {
              margin: 0;
              font-size: 13.5px;
              color: var(--muted);
            }
            .section-pattern {
              margin-top: 10px;
              font-size: 12.5px;
              color: var(--subtle);
            }
            .flow-track-box {
              padding: 18px 28px;
              background: #f8fafc;
              border-bottom: 1px solid var(--border);
            }
            .flow-track-title {
              font-size: 11.5px;
              font-weight: 700;
              color: var(--muted);
              margin: 0 0 10px;
            }
            .flow-track {
              display: flex;
              align-items: stretch;
              gap: 8px;
              overflow-x: auto;
              padding-bottom: 4px;
            }
            .flow-node {
              flex: 0 0 185px;
              background: var(--surface);
              border: 1px solid var(--border-strong);
              border-radius: 10px;
              padding: 10px 12px;
              text-decoration: none;
              color: var(--text);
              display: flex;
              flex-direction: column;
              justify-content: space-between;
              gap: 4px;
            }
            .flow-node:hover {
              border-color: var(--primary);
              box-shadow: var(--shadow-sm);
            }
            .flow-step-id {
              font-size: 11px;
              font-weight: 800;
              color: var(--primary);
            }
            .flow-node-title {
              font-size: 12.5px;
              font-weight: 700;
              line-height: 1.3;
            }
            .flow-arrow {
              flex: 0 0 auto;
              display: flex;
              align-items: center;
              color: var(--primary);
              font-weight: 800;
              font-size: 16px;
            }
            .steps-list {
              padding: 24px 28px 28px;
              display: flex;
              flex-direction: column;
              gap: 24px;
            }
            .step-card {
              border: 1px solid var(--border);
              border-radius: 12px;
              overflow: hidden;
              background: var(--surface);
            }
            .step-head {
              padding: 14px 20px;
              background: #fcfdff;
              border-bottom: 1px solid var(--border);
              display: flex;
              flex-wrap: wrap;
              align-items: center;
              justify-content: space-between;
              gap: 10px;
            }
            .step-title-group {
              display: flex;
              flex-wrap: wrap;
              align-items: center;
              gap: 10px;
            }
            .step-id-badge {
              font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
              font-size: 12px;
              font-weight: 700;
              background: #0f172a;
              color: #ffffff;
              padding: 3px 8px;
              border-radius: 6px;
            }
            .step-title {
              font-size: 15.5px;
              font-weight: 700;
              margin: 0;
            }
            .status-transition {
              display: inline-flex;
              align-items: center;
              gap: 6px;
              font-size: 12px;
              font-weight: 700;
            }
            .status-chip {
              display: inline-flex;
              align-items: center;
              padding: 3px 10px;
              border-radius: 999px;
              font-size: 12px;
              font-weight: 700;
              border: 1px solid transparent;
            }
            .chip-draft { background: var(--slate-soft); color: #334155; border-color: #cbd5e1; }
            .chip-scheduled { background: var(--amber-soft); color: var(--amber); border-color: #fcd34d; }
            .chip-review { background: var(--indigo-soft); color: var(--indigo); border-color: #c7d2fe; }
            .chip-posting { background: var(--primary-soft); color: var(--primary); border-color: #bfdbfe; }
            .chip-published { background: var(--emerald-soft); color: var(--emerald); border-color: #a7f3d0; }
            .chip-expired { background: var(--orange-soft); color: var(--orange); border-color: #fdba74; }
            .chip-failed { background: var(--red-soft); color: var(--red); border-color: #fca5a5; }
            .step-body {
              padding: 18px 20px 20px;
              display: grid;
              grid-template-columns: minmax(250px, 310px) minmax(0, 1fr);
              gap: 20px;
              align-items: start;
            }
            .detail-label {
              font-size: 11px;
              font-weight: 700;
              color: var(--subtle);
              text-transform: uppercase;
              letter-spacing: 0.04em;
              margin: 12px 0 4px;
            }
            .detail-label:first-child { margin-top: 0; }
            .detail-text {
              margin: 0;
              font-size: 13px;
              color: var(--text);
            }
            .checks-list {
              margin: 4px 0 0;
              padding-left: 18px;
              font-size: 12.5px;
              color: var(--muted);
            }
            .checks-list li { margin-bottom: 4px; }
            .note-box {
              margin-top: 10px;
              padding: 8px 10px;
              border-radius: 8px;
              background: var(--amber-soft);
              color: var(--amber);
              font-size: 12px;
            }
            .asset-path {
              margin-top: 12px;
              padding: 7px 9px;
              border-radius: 8px;
              background: var(--slate-soft);
              font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
              font-size: 11px;
              color: #334155;
              word-break: break-all;
            }
            .shot-frame {
              border: 1px solid var(--border-strong);
              border-radius: 10px;
              overflow: hidden;
              background: #f9fafb;
              box-shadow: var(--shadow-sm);
            }
            .shot-button {
              display: block;
              width: 100%;
              padding: 0;
              border: 0;
              background: #f9fafb;
              cursor: zoom-in;
            }
            .shot-img {
              display: block;
              width: 100%;
              height: auto;
              background: #f9fafb;
            }
            .shot-footer {
              display: flex;
              align-items: center;
              justify-content: space-between;
              gap: 8px;
              padding: 6px 12px;
              font-size: 11px;
              color: var(--subtle);
              background: #ffffff;
              border-top: 1px solid var(--border);
            }
            .lightbox {
              position: fixed;
              inset: 0;
              background: rgba(15, 23, 42, 0.9);
              display: none;
              flex-direction: column;
              align-items: center;
              justify-content: center;
              z-index: 1000;
              padding: 20px;
            }
            .lightbox.open { display: flex; }
            .lightbox-bar {
              width: min(1240px, 100%);
              display: flex;
              align-items: center;
              justify-content: space-between;
              color: #ffffff;
              margin-bottom: 12px;
              gap: 12px;
            }
            .lightbox-caption { font-size: 14px; font-weight: 700; }
            .lightbox-actions { display: flex; gap: 8px; }
            .lb-btn {
              background: rgba(255, 255, 255, 0.14);
              color: #ffffff;
              border: 1px solid rgba(255, 255, 255, 0.25);
              border-radius: 8px;
              padding: 6px 12px;
              cursor: pointer;
              font-size: 13px;
              font-weight: 600;
            }
            .lb-btn:hover { background: rgba(255, 255, 255, 0.24); }
            .lightbox-body {
              max-width: min(1240px, 100%);
              max-height: calc(100vh - 96px);
              overflow: auto;
              border-radius: 10px;
              background: #f9fafb;
              padding: 8px;
            }
            .lightbox-body img {
              display: block;
              max-width: 100%;
              height: auto;
            }
            @media (max-width: 1024px) {
              .layout { grid-template-columns: 1fr; }
              .sidebar { position: static; height: auto; border-right: 0; border-bottom: 1px solid var(--border); }
              .main { padding: 20px; }
              .overview-grid { grid-template-columns: 1fr; }
              .step-body { grid-template-columns: 1fr; }
            }
          </style>
        </head>
        <body>
          <div class="layout">
            <aside class="sidebar">
              <p class="brand">tewaketter</p>
              <p class="brand-sub">投稿ステータス遷移ガイド（E2E 撮影）</p>
              <p class="nav-heading">フロー・セクション</p>
              <ul class="nav-list">
                #{@sections.map { |section| render_nav_item(section) }.join("\n")}
              </ul>
              <p class="nav-heading">マニュアル用ファイル</p>
              <ul class="nav-list">
                <li><a class="nav-link" href="./README.md"><span class="nav-title">README.md（Markdown 版マニュアル）</span></a></li>
                <li><a class="nav-link" href="../e2e_report/index.html"><span class="nav-title">e2e_report（全機能 E2E レポート）</span></a></li>
              </ul>
            </aside>

            <main class="main">
              <section class="hero">
                <h1>投稿ステータス遷移ガイド（E2E スクリーンショット集）</h1>
                <p>公開設定（予約なし・時間指定予約・レビュー付き予約）ごとのステータス進捗トラッカーの変化を、Headless Chrome の E2E 自動テストで操作しながら Retina 2x 解像度で切り抜き撮影しました。各 PNG 画像はそのままマニュアル素材として利用できます。</p>
                <div class="stats">
                  <div class="stat-card">
                    <span class="stat-label">公開設定フロー</span>
                    <span class="stat-value">3 種類</span>
                  </div>
                  <div class="stat-card">
                    <span class="stat-label">収録スクリーンショット</span>
                    <span class="stat-value">#{total_steps} 枚</span>
                  </div>
                  <div class="stat-card">
                    <span class="stat-label">出力形式</span>
                    <span class="stat-value">PNG (2x) + MD / HTML</span>
                  </div>
                  <div class="stat-card">
                    <span class="stat-label">自動撮影日時</span>
                    <span class="stat-value" style="font-size:14px;">#{h(generated_at)}</span>
                  </div>
                </div>
              </section>

              <section class="overview-grid" aria-label="公開設定ごとの 3 つのフロー">
                #{FLOW_OVERVIEW.map { |flow| render_overview_card(flow) }.join("\n")}
              </section>

              #{@sections.map { |section| render_section(section) }.join("\n")}
            </main>
          </div>

          <div id="lightbox" class="lightbox" role="dialog" aria-modal="true" aria-label="スクリーンショット拡大表示">
            <div class="lightbox-bar">
              <div id="lightbox-caption" class="lightbox-caption"></div>
              <div class="lightbox-actions">
                <button type="button" class="lb-btn" id="lb-prev">← 前へ</button>
                <button type="button" class="lb-btn" id="lb-next">次へ →</button>
                <button type="button" class="lb-btn" id="lb-close">閉じる (Esc)</button>
              </div>
            </div>
            <div class="lightbox-body">
              <img id="lightbox-img" src="" alt="">
            </div>
          </div>

          <script>
            (() => {
              const triggers = Array.from(document.querySelectorAll('[data-lightbox-src]'));
              const lightbox = document.getElementById('lightbox');
              const img = document.getElementById('lightbox-img');
              const caption = document.getElementById('lightbox-caption');
              const prevBtn = document.getElementById('lb-prev');
              const nextBtn = document.getElementById('lb-next');
              const closeBtn = document.getElementById('lb-close');
              const focusableButtons = [prevBtn, nextBtn, closeBtn];
              let currentIndex = -1;
              let lastTrigger = null;

              function openAt(index, triggerEl = null) {
                if (index < 0 || index >= triggers.length) return;
                const wasOpen = lightbox.classList.contains('open');
                if (!wasOpen) {
                  const active = document.activeElement;
                  lastTrigger = triggerEl || (active instanceof HTMLElement && active !== document.body ? active : triggers[index]);
                }
                currentIndex = index;
                const el = triggers[currentIndex];
                img.src = el.dataset.lightboxSrc;
                img.alt = el.dataset.lightboxCaption;
                caption.textContent = el.dataset.lightboxCaption;
                lightbox.classList.add('open');
                document.body.style.overflow = 'hidden';
                if (!wasOpen) {
                  closeBtn.focus();
                }
              }

              function close() {
                if (!lightbox.classList.contains('open')) return;
                lightbox.classList.remove('open');
                document.body.style.overflow = '';
                const restoreTarget = lastTrigger;
                lastTrigger = null;
                if (restoreTarget && typeof restoreTarget.focus === 'function') {
                  restoreTarget.focus();
                }
              }

              function trapFocus(event) {
                const first = focusableButtons[0];
                const last = focusableButtons[focusableButtons.length - 1];
                const active = document.activeElement;
                if (event.shiftKey) {
                  if (active === first || !lightbox.contains(active)) {
                    event.preventDefault();
                    last.focus();
                  }
                } else if (active === last || !lightbox.contains(active)) {
                  event.preventDefault();
                  first.focus();
                }
              }

              triggers.forEach((el, index) => el.addEventListener('click', () => openAt(index, el)));
              prevBtn.addEventListener('click', () => openAt((currentIndex - 1 + triggers.length) % triggers.length));
              nextBtn.addEventListener('click', () => openAt((currentIndex + 1) % triggers.length));
              closeBtn.addEventListener('click', close);
              lightbox.addEventListener('click', (event) => { if (event.target === lightbox) close(); });
              document.addEventListener('keydown', (event) => {
                if (!lightbox.classList.contains('open')) return;
                if (event.key === 'Escape') close();
                if (event.key === 'Tab') trapFocus(event);
                if (event.key === 'ArrowLeft') openAt((currentIndex - 1 + triggers.length) % triggers.length);
                if (event.key === 'ArrowRight') openAt((currentIndex + 1) % triggers.length);
              });
            })();
          </script>
        </body>
        </html>
      HTML
    end

    private

    def h(text)
      CGI.escapeHTML(text.to_s)
    end

    def chip_class(label)
      case label.to_s
      when /失敗/ then "chip-failed"
      when /時間切れ|NGあり/ then "chip-expired"
      when /投稿済み/ then "chip-published"
      when /投稿中|送信中/ then "chip-posting"
      when /レビュー/ then "chip-review"
      when /予約/ then "chip-scheduled"
      else "chip-draft"
      end
    end

    def render_overview_card(flow)
      <<~HTML
        <article class="overview-card">
          <h3>#{h(flow[:number])} #{h(flow[:name])}</h3>
          <p><strong>設定:</strong> #{h(flow[:condition])}</p>
          <p><strong>取消・異常系:</strong> #{h(flow[:failure])}</p>
          <div class="overview-steps">#{h(flow[:steps])}</div>
        </article>
      HTML
    end

    def render_nav_item(section)
      <<~HTML
        <li>
          <a class="nav-link" href="##{h(section[:id])}">
            <span>
              <span class="nav-id">#{h(section[:id])}</span>
              <span class="nav-title">#{h(section[:title])}</span>
            </span>
            <span class="count-pill">#{section[:steps].size}</span>
          </a>
        </li>
      HTML
    end

    def render_section(section)
      flow_html = section[:steps].each_with_index.map do |step, idx|
        arrow = idx.zero? ? "" : %(<div class="flow-arrow" aria-hidden="true">→</div>)
        <<~HTML
          #{arrow}
          <a class="flow-node" href="##{h(step[:step_id])}">
            <span class="flow-step-id">#{h(step[:step_id])}</span>
            <span class="flow-node-title">#{h(step[:title])}</span>
            <span class="status-chip #{chip_class(step[:status_label])}">#{h(step[:status_label])}</span>
          </a>
        HTML
      end.join("\n")

      steps_html = section[:steps].map { |step| render_step(step) }.join("\n")

      <<~HTML
        <section id="#{h(section[:id])}" class="guide-section">
          <div class="section-header">
            <div class="section-top">
              <span class="section-id">#{h(section[:id])}</span>
              <span class="flow-pill">#{h(section[:flow_badge])}</span>
            </div>
            <h2>#{h(section[:title])}</h2>
            <p class="section-summary">#{h(section[:summary])}</p>
            <p class="section-pattern"><strong>主な状態遷移:</strong> #{h(section[:transition_pattern])}</p>
          </div>

          <div class="flow-track-box">
            <p class="flow-track-title">収録ステップ（クリックで該当スクリーンショットへ移動）</p>
            <div class="flow-track">
              #{flow_html}
            </div>
          </div>

          <div class="steps-list">
            #{steps_html}
          </div>
        </section>
      HTML
    end

    def render_step(step)
      transition_html =
        if step[:from_status].present?
          %(<span class="status-chip #{chip_class(step[:from_status])}">#{h(step[:from_status])}</span><span aria-hidden="true">→</span><span class="status-chip #{chip_class(step[:status_label])}">#{h(step[:status_label])}</span>)
        else
          %(<span class="status-chip #{chip_class(step[:status_label])}">#{h(step[:status_label])}</span>)
        end

      checks_html =
        if Array(step[:checks]).any?
          items = step[:checks].map { |check| "<li>#{h(check)}</li>" }.join("\n")
          %(<p class="detail-label">画面で確認できること</p><ul class="checks-list">#{items}</ul>)
        else
          ""
        end

      note_html = step[:note].present? ? %(<div class="note-box">#{h(step[:note])}</div>) : ""
      caption = "#{step[:step_id]} #{step[:title]}（#{step[:status_label]}）"

      <<~HTML
        <article id="#{h(step[:step_id])}" class="step-card">
          <div class="step-head">
            <div class="step-title-group">
              <span class="step-id-badge">#{h(step[:step_id])}</span>
              <h3 class="step-title">#{h(step[:title])}</h3>
            </div>
            <div class="status-transition">#{transition_html}</div>
          </div>
          <div class="step-body">
            <div>
              <p class="detail-label">操作 / きっかけ（#{h(step[:actor])}）</p>
              <p class="detail-text">#{h(step[:trigger])}</p>
              #{checks_html}
              #{note_html}
              <div class="asset-path">![#{h(step[:title])}](#{h(step[:screenshot])})</div>
            </div>
            <div class="shot-frame">
              <button type="button" class="shot-button" data-lightbox-src="#{h(step[:screenshot])}" data-lightbox-caption="#{h(caption)}">
                <img class="shot-img" src="#{h(step[:screenshot])}" alt="#{h(caption)}" loading="lazy">
              </button>
              <div class="shot-footer">
                <span>#{h(step[:filename])}</span>
                <span>クリックで拡大（左右キーで移動）</span>
              </div>
            </div>
          </div>
        </article>
      HTML
    end
  end
end
