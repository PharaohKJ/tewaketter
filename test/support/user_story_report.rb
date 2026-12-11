require "base64"
require "cgi"
require "fileutils"
require "json"
require "zlib"

module UserStoryReport
  REPORT_DIR = Rails.root.join("docs", "e2e_report")
  SCREENSHOTS_DIR = REPORT_DIR.join("screenshots")
  DATA_DIR = REPORT_DIR.join("data")
  HTML_PATH = REPORT_DIR.join("index.html")

  class << self
    def ensure_directories!
      FileUtils.mkdir_p(SCREENSHOTS_DIR)
      FileUtils.mkdir_p(DATA_DIR)
    end

    def write_story(story_data)
      ensure_directories!
      path = DATA_DIR.join("#{story_data.fetch(:id)}.json")
      File.write(path, JSON.pretty_generate(story_data))
      build_html!
    end

    def build_html!
      ensure_directories!
      stories = Dir.glob(DATA_DIR.join("*.json")).sort.map do |file|
        JSON.parse(File.read(file), symbolize_names: true)
      end
      stories.sort_by! { |story| story[:id].to_s }
      File.write(HTML_PATH, HtmlBuilder.new(stories).render)
      HTML_PATH
    end

    # 外部画像ライブラリに依存せず、見栄えの良いサンプルPNGを生成する
    def sample_png_bytes(width: 480, height: 320, theme: :campaign)
      palette = case theme
      when :project
        { top: [ 30, 64, 175 ], bottom: [ 14, 165, 233 ], accent: [ 255, 255, 255 ], badge: [ 250, 204, 21 ] }
      else
        { top: [ 234, 88, 12 ], bottom: [ 244, 63, 94 ], accent: [ 255, 255, 255 ], badge: [ 254, 240, 138 ] }
      end

      raw = String.new(capacity: height * (1 + width * 3), encoding: Encoding::BINARY)
      cx = width / 2.0
      cy = height / 2.0
      outer_r2 = ([ width, height ].min * 0.28)**2
      inner_r2 = ([ width, height ].min * 0.16)**2

      height.times do |y|
        raw << "\x00".b
        t = y.to_f / [ height - 1, 1 ].max
        base_r = (palette[:top][0] * (1.0 - t) + palette[:bottom][0] * t).round
        base_g = (palette[:top][1] * (1.0 - t) + palette[:bottom][1] * t).round
        base_b = (palette[:top][2] * (1.0 - t) + palette[:bottom][2] * t).round

        width.times do |x|
          border = x < 10 || x >= width - 10 || y < 10 || y >= height - 10
          dx = x - cx
          dy = y - cy
          dist2 = dx * dx + dy * dy
          stripe = ((x + y) % 48) < 6

          if border
            r, g, b = palette[:accent]
          elsif dist2 <= inner_r2
            r, g, b = palette[:badge]
          elsif dist2 <= outer_r2
            r, g, b = palette[:accent]
          elsif stripe
            r = [ base_r + 18, 255 ].min
            g = [ base_g + 18, 255 ].min
            b = [ base_b + 18, 255 ].min
          else
            r, g, b = base_r, base_g, base_b
          end

          raw << r.chr << g.chr << b.chr
        end
      end

      chunk = ->(type, data) { [ data.bytesize ].pack("N") + type + data + [ Zlib.crc32(type + data) ].pack("N") }
      "\x89PNG\r\n\x1a\n".b +
        chunk.call("IHDR", [ width, height, 8, 2, 0, 0, 0 ].pack("NNC5")) +
        chunk.call("IDAT", Zlib::Deflate.deflate(raw)) +
        chunk.call("IEND", "".b)
    end
  end

  module TestHelpers
    def start_story(id:, title:, persona:, user_story:, use_cases:, preconditions: nil)
      UserStoryReport.ensure_directories!
      @current_story = {
        id: id,
        title: title,
        persona: persona,
        user_story: user_story,
        use_cases: use_cases,
        preconditions: preconditions,
        recorded_at: Time.current.in_time_zone("Asia/Tokyo").strftime("%Y-%m-%d %H:%M:%S %Z"),
        steps: []
      }
      @previous_step_path = nil
    end

    def capture_step(slug:, screen_name:, actor:, action:, checks: [], note: nil)
      raise "start_story must be called before capture_step" unless @current_story

      wait_for_images_loaded
      step_number = @current_story[:steps].size + 1
      step_id = format("%s-%02d", @current_story[:id], step_number)
      filename = format("%s_%02d_%s.png", @current_story[:id].downcase.tr("-", ""), step_number, slug)
      screenshot_path = UserStoryReport::SCREENSHOTS_DIR.join(filename)

      save_full_page_screenshot(screenshot_path)

      current_uri = URI.parse(page.current_url)
      current_path = current_uri.path
      current_path = "#{current_path}?#{current_uri.query}" if current_uri.query.present?

      @current_story[:steps] << {
        step_id: step_id,
        number: step_number,
        screen_name: screen_name,
        actor: actor,
        action: action,
        from_path: @previous_step_path,
        path: current_path,
        page_title: page.title,
        checks: Array(checks),
        note: note,
        screenshot: "screenshots/#{filename}"
      }
      @previous_step_path = current_path
    end

    def finish_story!
      raise "start_story must be called before finish_story!" unless @current_story

      UserStoryReport.write_story(@current_story)
      @current_story = nil
      @previous_step_path = nil
    end

    private

    def wait_for_images_loaded
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 2.0
      loop do
        ready = page.evaluate_script("Array.from(document.images).every(img => img.complete)")
        break if ready
        break if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline

        sleep 0.05
      end
    rescue StandardError
      nil
    end

    def save_full_page_screenshot(path)
      page.execute_script("window.scrollTo(0, 0)")
      result = page.driver.browser.execute_cdp(
        "Page.captureScreenshot",
        format: "png",
        fromSurface: true,
        captureBeyondViewport: true
      )
      File.binwrite(path, Base64.decode64(result.fetch("data")))
    rescue StandardError
      page.save_screenshot(path.to_s)
    end
  end

  class HtmlBuilder
    def initialize(stories)
      @stories = stories
    end

    def render
      total_steps = @stories.sum { |story| story[:steps].size }
      generated_at = Time.current.in_time_zone("Asia/Tokyo").strftime("%Y-%m-%d %H:%M:%S JST")

      <<~HTML
        <!DOCTYPE html>
        <html lang="ja">
        <head>
          <meta charset="UTF-8">
          <meta name="viewport" content="width=device-width, initial-scale=1.0">
          <title>tewaketter ユーザーストーリー E2E 画面遷移レポート</title>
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
              --indigo: #4f46e5;
              --indigo-soft: #eef2ff;
              --emerald: #059669;
              --emerald-soft: #ecfdf5;
              --amber: #b45309;
              --amber-soft: #fffbeb;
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
              letter-spacing: -0.02em;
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
              transition: background 0.15s, border-color 0.15s;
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
              max-width: 1240px;
              width: 100%;
            }
            .hero {
              background: linear-gradient(135deg, #1d4ed8 0%, #0f172a 100%);
              color: #ffffff;
              border-radius: 16px;
              padding: 28px 32px;
              box-shadow: var(--shadow-md);
            }
            .hero h1 {
              margin: 0 0 8px;
              font-size: 26px;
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
              font-size: 20px;
              font-weight: 800;
              margin-top: 2px;
              display: block;
            }
            .story-section {
              margin-top: 40px;
              background: var(--surface);
              border: 1px solid var(--border);
              border-radius: 16px;
              box-shadow: var(--shadow-sm);
              overflow: hidden;
            }
            .story-header {
              padding: 24px 28px;
              border-bottom: 1px solid var(--border);
              background: linear-gradient(180deg, #ffffff 0%, #f8fafc 100%);
            }
            .story-top {
              display: flex;
              flex-wrap: wrap;
              align-items: center;
              gap: 10px;
              margin-bottom: 8px;
            }
            .story-badge {
              background: var(--primary);
              color: #ffffff;
              font-weight: 800;
              font-size: 12px;
              padding: 3px 10px;
              border-radius: 999px;
            }
            .uc-pill {
              background: var(--slate-soft);
              color: var(--muted);
              font-size: 11px;
              font-weight: 600;
              padding: 3px 8px;
              border-radius: 6px;
              border: 1px solid var(--border);
            }
            .story-header h2 {
              margin: 0 0 10px;
              font-size: 21px;
            }
            .story-quote {
              margin: 0;
              padding: 12px 16px;
              border-left: 4px solid var(--primary);
              background: var(--primary-soft);
              border-radius: 0 8px 8px 0;
              font-size: 14px;
              color: #1e3a8a;
            }
            .story-meta {
              margin-top: 10px;
              font-size: 12px;
              color: var(--subtle);
              display: flex;
              flex-wrap: wrap;
              gap: 16px;
            }
            .flow-box {
              padding: 20px 28px;
              background: #f8fafc;
              border-bottom: 1px solid var(--border);
            }
            .flow-title {
              font-size: 12px;
              font-weight: 700;
              color: var(--muted);
              margin: 0 0 12px;
              letter-spacing: 0.04em;
            }
            .flow-track {
              display: flex;
              align-items: stretch;
              gap: 8px;
              overflow-x: auto;
              padding-bottom: 6px;
            }
            .flow-node {
              flex: 0 0 190px;
              background: var(--surface);
              border: 1px solid var(--border-strong);
              border-radius: 10px;
              padding: 10px 12px;
              text-decoration: none;
              color: var(--text);
              display: flex;
              flex-direction: column;
              justify-content: space-between;
              transition: transform 0.15s, border-color 0.15s, box-shadow 0.15s;
            }
            .flow-node:hover {
              transform: translateY(-2px);
              border-color: var(--primary);
              box-shadow: var(--shadow-sm);
            }
            .flow-step-id {
              font-size: 11px;
              font-weight: 800;
              color: var(--primary);
            }
            .flow-screen {
              font-size: 13px;
              font-weight: 700;
              margin: 3px 0;
              line-height: 1.3;
            }
            .flow-path {
              font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
              font-size: 11px;
              color: var(--subtle);
              word-break: break-all;
            }
            .flow-arrow {
              flex: 0 0 auto;
              display: flex;
              align-items: center;
              color: var(--primary);
              font-weight: 800;
              font-size: 18px;
              padding: 0 2px;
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
              padding: 16px 20px;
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
            .step-screen-name {
              font-size: 16px;
              font-weight: 700;
              margin: 0;
            }
            .actor-badge {
              font-size: 12px;
              font-weight: 700;
              padding: 3px 10px;
              border-radius: 999px;
            }
            .actor-admin { background: var(--indigo-soft); color: var(--indigo); }
            .actor-participant { background: var(--emerald-soft); color: var(--emerald); }
            .actor-system { background: var(--amber-soft); color: var(--amber); }
            .actor-guest { background: var(--slate-soft); color: var(--muted); }
            .step-body {
              padding: 18px 20px 20px;
              display: grid;
              grid-template-columns: minmax(260px, 340px) minmax(0, 1fr);
              gap: 20px;
              align-items: start;
            }
            .step-details {
              font-size: 13px;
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
            .transition-path {
              font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
              font-size: 12px;
              background: var(--slate-soft);
              padding: 6px 10px;
              border-radius: 8px;
              word-break: break-all;
              color: #1e293b;
            }
            .action-text {
              margin: 0;
              font-size: 13.5px;
              color: var(--text);
            }
            .checks-list {
              margin: 4px 0 0;
              padding-left: 18px;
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
            .browser-frame {
              border: 1px solid var(--border-strong);
              border-radius: 10px;
              overflow: hidden;
              background: #ffffff;
              box-shadow: var(--shadow-sm);
            }
            .browser-bar {
              display: flex;
              align-items: center;
              gap: 8px;
              padding: 7px 12px;
              background: #f1f5f9;
              border-bottom: 1px solid var(--border);
              font-size: 11px;
              color: var(--subtle);
            }
            .dots {
              display: inline-flex;
              gap: 5px;
            }
            .dot {
              width: 9px;
              height: 9px;
              border-radius: 50%;
              display: inline-block;
            }
            .dot-r { background: #f87171; }
            .dot-y { background: #fbbf24; }
            .dot-g { background: #34d399; }
            .address-bar {
              flex: 1;
              background: #ffffff;
              border: 1px solid var(--border);
              border-radius: 5px;
              padding: 2px 8px;
              font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
              color: var(--muted);
              overflow: hidden;
              text-overflow: ellipsis;
              white-space: nowrap;
            }
            .shot-button {
              display: block;
              width: 100%;
              padding: 0;
              border: 0;
              background: #ffffff;
              cursor: zoom-in;
            }
            .shot-img {
              display: block;
              width: 100%;
              height: auto;
              max-height: 520px;
              object-fit: contain;
              object-position: top;
              background: #f8fafc;
            }
            .shot-hint {
              text-align: right;
              padding: 6px 10px;
              font-size: 11px;
              color: var(--subtle);
              background: #f8fafc;
              border-top: 1px solid var(--border);
            }
            .step-connector {
              display: flex;
              align-items: center;
              justify-content: center;
              gap: 8px;
              margin: -12px 0;
              color: var(--primary);
              font-size: 12px;
              font-weight: 700;
            }
            .lightbox {
              position: fixed;
              inset: 0;
              background: rgba(15, 23, 42, 0.88);
              display: none;
              flex-direction: column;
              align-items: center;
              justify-content: center;
              z-index: 1000;
              padding: 20px;
            }
            .lightbox.open { display: flex; }
            .lightbox-bar {
              width: min(1280px, 100%);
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
              max-width: min(1280px, 100%);
              max-height: calc(100vh - 96px);
              overflow: auto;
              border-radius: 10px;
              background: #ffffff;
              box-shadow: 0 20px 60px rgba(0, 0, 0, 0.45);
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
              .step-body { grid-template-columns: 1fr; }
            }
          </style>
        </head>
        <body>
          <div class="layout">
            <aside class="sidebar">
              <p class="brand">tewaketter</p>
              <p class="brand-sub">ユーザーストーリー E2E 画面遷移レポート</p>
              <p class="nav-heading">ユーザーストーリー一覧</p>
              <ul class="nav-list">
                #{@stories.map { |story| render_nav_item(story) }.join("\n")}
              </ul>
              <p class="nav-heading">関連ドキュメント</p>
              <ul class="nav-list">
                <li><a class="nav-link" href="../user_stories.md"><span class="nav-title">user_stories.md（ストーリー定義）</span></a></li>
                <li><a class="nav-link" href="../use_cases.md"><span class="nav-title">use_cases.md（ユースケース）</span></a></li>
              </ul>
            </aside>

            <main class="main">
              <section class="hero">
                <h1>ユーザーストーリー E2E 画面遷移レポート</h1>
                <p>docs/user_stories.md に定義したユーザーストーリーに沿って Headless Chrome で E2E テストを実行し、各画面遷移のスクリーンショットを記録した結果です。X API・X 認証・AI 校正はテスト用モックを使用しています。</p>
                <div class="stats">
                  <div class="stat-card">
                    <span class="stat-label">ユーザーストーリー数</span>
                    <span class="stat-value">#{@stories.size} 件</span>
                  </div>
                  <div class="stat-card">
                    <span class="stat-label">記録した画面遷移</span>
                    <span class="stat-value">#{total_steps} ステップ</span>
                  </div>
                  <div class="stat-card">
                    <span class="stat-label">X API モード</span>
                    <span class="stat-value">MockClient</span>
                  </div>
                  <div class="stat-card">
                    <span class="stat-label">レポート生成日時</span>
                    <span class="stat-value" style="font-size:15px;">#{h(generated_at)}</span>
                  </div>
                </div>
              </section>

              #{@stories.map { |story| render_story(story) }.join("\n")}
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
              let currentIndex = -1;

              function openAt(index) {
                if (index < 0 || index >= triggers.length) return;
                currentIndex = index;
                const el = triggers[currentIndex];
                img.src = el.dataset.lightboxSrc;
                img.alt = el.dataset.lightboxCaption;
                caption.textContent = el.dataset.lightboxCaption;
                lightbox.classList.add('open');
                document.body.style.overflow = 'hidden';
              }

              function close() {
                lightbox.classList.remove('open');
                document.body.style.overflow = '';
              }

              triggers.forEach((el, index) => {
                el.addEventListener('click', () => openAt(index));
              });
              document.getElementById('lb-prev').addEventListener('click', () => openAt((currentIndex - 1 + triggers.length) % triggers.length));
              document.getElementById('lb-next').addEventListener('click', () => openAt((currentIndex + 1) % triggers.length));
              document.getElementById('lb-close').addEventListener('click', close);
              lightbox.addEventListener('click', (event) => { if (event.target === lightbox) close(); });
              document.addEventListener('keydown', (event) => {
                if (!lightbox.classList.contains('open')) return;
                if (event.key === 'Escape') close();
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

    def render_nav_item(story)
      <<~HTML
        <li>
          <a class="nav-link" href="##{h(story[:id])}">
            <span>
              <span class="nav-id">#{h(story[:id])}</span>
              <span class="nav-title">#{h(story[:title])}</span>
            </span>
            <span class="count-pill">#{story[:steps].size}</span>
          </a>
        </li>
      HTML
    end

    def render_story(story)
      use_cases_html = Array(story[:use_cases]).map { |uc| %(<span class="uc-pill">#{h(uc)}</span>) }.join("\n")
      flow_html = story[:steps].each_with_index.map do |step, idx|
        arrow = idx.zero? ? "" : %(<div class="flow-arrow" aria-hidden="true">→</div>)
        <<~HTML
          #{arrow}
          <a class="flow-node" href="##{h(step[:step_id])}">
            <span class="flow-step-id">#{h(step[:step_id])}</span>
            <span class="flow-screen">#{h(step[:screen_name])}</span>
            <span class="flow-path">#{h(step[:path])}</span>
          </a>
        HTML
      end.join("\n")

      steps_html = story[:steps].each_with_index.map do |step, idx|
        connector = idx.zero? ? "" : %(<div class="step-connector" aria-hidden="true">↓ 画面遷移</div>)
        "#{connector}\n#{render_step(step)}"
      end.join("\n")

      precondition_html = story[:preconditions].present? ? %(<span><strong>前提:</strong> #{h(story[:preconditions])}</span>) : ""

      <<~HTML
        <section id="#{h(story[:id])}" class="story-section">
          <div class="story-header">
            <div class="story-top">
              <span class="story-badge">#{h(story[:id])}</span>
              #{use_cases_html}
            </div>
            <h2>#{h(story[:title])}</h2>
            <blockquote class="story-quote">#{h(story[:user_story])}</blockquote>
            <div class="story-meta">
              <span><strong>主アクター:</strong> #{h(story[:persona])}</span>
              #{precondition_html}
              <span><strong>記録ステップ:</strong> #{story[:steps].size} 件</span>
            </div>
          </div>

          <div class="flow-box">
            <p class="flow-title">画面遷移フロー（クリックで該当ステップへ移動）</p>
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
      actor_class = case step[:actor].to_s
      when /管理者/ then "actor-admin"
      when /参加者/ then "actor-participant"
      when /システム/ then "actor-system"
      else "actor-guest"
      end

      path_display = if step[:from_path].present? && step[:from_path] != step[:path]
        "#{step[:from_path]} → #{step[:path]}"
      else
        step[:path]
      end

      checks_html = if Array(step[:checks]).any?
        items = step[:checks].map { |check| "<li>#{h(check)}</li>" }.join("\n")
        %(<p class="detail-label">確認ポイント</p><ul class="checks-list">#{items}</ul>)
      else
        ""
      end

      note_html = step[:note].present? ? %(<div class="note-box">#{h(step[:note])}</div>) : ""
      caption = "#{step[:step_id]} #{step[:screen_name]} (#{step[:path]})"

      <<~HTML
        <article id="#{h(step[:step_id])}" class="step-card">
          <div class="step-head">
            <div class="step-title-group">
              <span class="step-id-badge">#{h(step[:step_id])}</span>
              <h3 class="step-screen-name">#{h(step[:screen_name])}</h3>
            </div>
            <span class="actor-badge #{actor_class}">#{h(step[:actor])}</span>
          </div>
          <div class="step-body">
            <div class="step-details">
              <p class="detail-label">操作内容</p>
              <p class="action-text">#{h(step[:action])}</p>
              <p class="detail-label">URL 遷移</p>
              <div class="transition-path">#{h(path_display)}</div>
              #{checks_html}
              #{note_html}
            </div>
            <div class="browser-frame">
              <div class="browser-bar">
                <span class="dots"><span class="dot dot-r"></span><span class="dot dot-y"></span><span class="dot dot-g"></span></span>
                <span class="address-bar">#{h(step[:path])}</span>
              </div>
              <button type="button" class="shot-button" data-lightbox-src="#{h(step[:screenshot])}" data-lightbox-caption="#{h(caption)}">
                <img class="shot-img" src="#{h(step[:screenshot])}" alt="#{h(caption)}" loading="lazy">
              </button>
              <div class="shot-hint">クリックでフルサイズ表示（左右キーで前後移動）</div>
            </div>
          </div>
        </article>
      HTML
    end
  end
end
