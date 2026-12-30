/**
 * GDBTU (广东工商职业技术大学) Kingo PC Timetable Parser & Auto-Sync Helper
 * Version: 2026.12.30.2
 *
 * Runs locally inside the Flutter InAppWebView. Zero credentials or PII are ever
 * collected or transmitted outside the device.
 */
(function (root) {
  'use strict';

  function decodeHtmlEntities(str) {
    if (!str) return '';
    return String(str)
      .replace(/&nbsp;/gi, ' ')
      .replace(/&amp;/gi, '&')
      .replace(/&lt;/gi, '<')
      .replace(/&gt;/gi, '>')
      .replace(/&quot;/gi, '"')
      .replace(/&#39;/gi, "'")
      .trim();
  }

  function stripTags(html) {
    return decodeHtmlEntities(String(html || '').replace(/<[^>]+>/g, ''));
  }

  /**
   * Expand Kingo week expression such as:
   *   "1-4,7-17" -> [1,2,3,4,7,...,17]
   *   "1-3,6-10,12-16", parity="双" -> [2,6,8,10,12,14,16]
   *   "6" -> [6]
   *
   * Kingo is not consistent about separators: depending on the page/version it
   * writes "1-16", "1~16", "1～16", "1至16", appends a "周" suffix, or folds the
   * parity into the expression ("1-16单周"). Treat all of them as the same
   * range so a course is never dropped because of spelling.
   */
  function expandWeeks(weeksRaw, parityHint) {
    if (!weeksRaw) return [];
    const cleaned = String(weeksRaw)
      .replace(/周/g, '')
      .replace(/[~～—–－至]/g, '-')
      .replace(/[（）()]/g, '')
      .trim();
    const set = new Set();
    const parts = cleaned.split(/[,，、\s]+/).filter(Boolean);

    for (const part of parts) {
      // A token may carry its own parity, e.g. "1-16单" from "1-16单周".
      const token = part.match(/^(\d+)(?:-(\d+))?(单|双)?$/);
      if (!token) continue;
      const start = parseInt(token[1], 10);
      const end = token[2] ? parseInt(token[2], 10) : start;
      const localParity = token[3] || '';
      if (isNaN(start) || isNaN(end) || start > end) continue;
      for (let w = start; w <= end; w++) {
        if (localParity === '单' && w % 2 === 0) continue;
        if (localParity === '双' && w % 2 === 1) continue;
        set.add(w);
      }
    }

    let list = Array.from(set).sort((a, b) => a - b);
    const hint = String(parityHint || '').replace(/[周\s（）()]/g, '');
    if (hint === '单' || hint === 'odd') {
      list = list.filter((w) => w % 2 === 1);
    } else if (hint === '双' || hint === 'even') {
      list = list.filter((w) => w % 2 === 0);
    }
    return list;
  }

  /**
   * Parse a single course <div> block inside a Kingo 2D grid <td> cell.
   * Verified live HTML pattern:
   *   <font style="font-weight: bolder">大学英语（三）</font>教师 1-3,6-10,12-16 双 [1-2]信义楼304
   *   <font style="font-weight: bolder">认知实习与社会实践</font>教师 6[1-4]校外实习基地10
   */
  function parseCourseBlockHtml(blockHtml, dayOfWeek) {
    if (!blockHtml || /class=["']?div_nokb["']?/i.test(blockHtml)) {
      return null;
    }

    const fontMatch = blockHtml.match(/<font[^>]*>([\s\S]*?)<\/font>/i);
    if (!fontMatch) {
      return null;
    }

    const courseName = stripTags(fontMatch[1]).trim();
    if (!courseName) return null;

    const restHtml = blockHtml.slice(fontMatch.index + fontMatch[0].length);
    const restText = stripTags(restHtml).replace(/\s+/g, ' ').trim();

    // Match: [optional teacher + space] <weeks> [周] [(]单|双[)] [周] [<start>(-<end>)] <location>
    // Weeks accept -, ~, ～, —, –, 至 as range separators and a trailing 周;
    // parity may be wrapped in half- or full-width parentheses.
    const detailRegex =
      /^(?:(.*?)\s+)?((?:\d+(?:[-~～—–－至]\d+)?)(?:[,，、]\d+(?:[-~～—–－至]\d+)?)*)\s*周?\s*(?:[（(]?\s*(单|双)\s*周?\s*[）)]?\s*周?)?\s*[\[［](\d+)(?:[-~～](\d+))?[\]］](.*)$/;
    const m = restText.match(detailRegex);
    if (!m) {
      return null;
    }

    const teacher = (m[1] || '').trim();
    const weeksRaw = (m[2] || '').trim();
    const parityChar = (m[3] || '').trim();
    const startPeriod = parseInt(m[4], 10);
    const endPeriod = m[5] ? parseInt(m[5], 10) : startPeriod;
    const location = (m[6] || '').trim();

    const weeks = expandWeeks(weeksRaw, parityChar);
    if (!weeks.length || isNaN(startPeriod) || isNaN(endPeriod)) {
      return null;
    }

    const parity = parityChar === '单' ? 'odd' : parityChar === '双' ? 'even' : 'all';
    const weeksDisplay = weeksRaw.replace(/周/g, '').trim();
    const weeksText = parityChar ? `${weeksDisplay} ${parityChar}周` : `${weeksDisplay}周`;

    return {
      name: courseName,
      teacher,
      dayOfWeek, // 1=Mon .. 7=Sun
      startPeriod,
      endPeriod,
      weeks,
      weeksText,
      parity,
      location,
      courseCode: '',
      credits: '',
      classCode: '',
      courseType: '',
      selectionStatus: '',
      isAutoExempt: false,
    };
  }

  /**
   * Parse Table 1 (2D timetable grid) + Table 2 (bottom course summary)
   * from a live Document (iframe contentDocument) OR from raw HTML string (for Node tests).
   */
  function parseKingoReportDocument(doc) {
    const tables = Array.from(doc.querySelectorAll('table'));
    let gridTable = null;
    let summaryTable = null;

    for (const tbl of tables) {
      const text = (tbl.textContent || '').replace(/\s+/g, '');
      if (!gridTable && text.includes('星期一') && text.includes('星期日')) {
        gridTable = tbl;
      } else if (!summaryTable && text.includes('上课班级代码') && text.includes('上课时间地点')) {
        summaryTable = tbl;
      }
    }

    const courses = [];
    const seenKeys = new Set();

    if (gridTable) {
      const rows = Array.from(gridTable.querySelectorAll('tr'));
      for (const row of rows) {
        const tds = Array.from(row.querySelectorAll('td'));
        if (tds.length < 7) continue;

        // Skip header row containing 星期一..星期日
        const rowHeaderCheck = tds[tds.length - 7].textContent || '';
        if (rowHeaderCheck.includes('星期一')) continue;

        // Because 上午/下午 use rowspan="2", row cell counts alternate 9 and 8.
        // The 7 weekday cells (Mon..Sun) are ALWAYS the last 7 <td> elements.
        const weekdayCells = tds.slice(-7);
        for (let dayIdx = 0; dayIdx < 7; dayIdx++) {
          const dayOfWeek = dayIdx + 1;
          const cell = weekdayCells[dayIdx];
          const divs = Array.from(cell.querySelectorAll('div'));

          if (divs.length > 0) {
            for (const div of divs) {
              const parsed = parseCourseBlockHtml(div.outerHTML, dayOfWeek);
              if (!parsed) continue;
              const dedupKey = [
                parsed.dayOfWeek,
                parsed.startPeriod,
                parsed.endPeriod,
                parsed.name,
                parsed.teacher,
                parsed.weeks.join(','),
                parsed.location,
              ].join('|');
              if (!seenKeys.has(dedupKey)) {
                seenKeys.add(dedupKey);
                courses.push(parsed);
              }
            }
          } else {
            const parsed = parseCourseBlockHtml(cell.innerHTML, dayOfWeek);
            if (parsed) {
              const dedupKey = [
                parsed.dayOfWeek,
                parsed.startPeriod,
                parsed.endPeriod,
                parsed.name,
                parsed.teacher,
                parsed.weeks.join(','),
                parsed.location,
              ].join('|');
              if (!seenKeys.has(dedupKey)) {
                seenKeys.add(dedupKey);
                courses.push(parsed);
              }
            }
          }
        }
      }
    }

    // Parse Table 2 summary for courseCode, credits, and unslotted/online courses
    const summaryByName = new Map();
    const unslottedCourses = [];
    const slottedNames = new Set(courses.map((c) => c.name));

    if (summaryTable) {
      const rows = Array.from(summaryTable.querySelectorAll('tr'));
      for (const row of rows) {
        const tds = Array.from(row.querySelectorAll('td')).map((td) =>
          (td.textContent || '').replace(/\s+/g, ' ').trim()
        );
        if (tds.length < 8) continue;
        if (tds[0].includes('上课班级代码')) continue;

        const classCode = tds[0];
        const rawCourse = tds[1]; // e.g. "[0006210]大学美育"
        const hours = tds[2];
        const credits = tds[3];
        const courseType = tds[4];
        const rawTeacher = tds[5].replace(/^\[[^\]]+\]/, '').trim();
        const status = tds[6];
        const timeLocation = tds[7];

        const codeMatch = rawCourse.match(/^\[([^\]]+)\](.*)$/);
        const courseCode = codeMatch ? codeMatch[1].trim() : '';
        const name = codeMatch ? codeMatch[2].trim() : rawCourse;

        if (!name) continue;
        summaryByName.set(name, {
          classCode,
          courseCode,
          hours,
          credits,
          courseType,
          selectionStatus: status,
          teacher: rawTeacher,
        });

        if (!slottedNames.has(name)) {
          unslottedCourses.push({
            name,
            courseCode,
            classCode,
            teacher: rawTeacher,
            credits,
            hours,
            courseType,
            status,
            timeLocation,
          });
        }
      }
    }

    // Enrich slotted courses with courseCode / credits / classCode / courseType (初修/重修/免听)
    for (const c of courses) {
      const meta = summaryByName.get(c.name);
      if (meta) {
        c.courseCode = meta.courseCode;
        c.credits = meta.credits;
        c.classCode = meta.classCode;
        c.courseType = meta.courseType || '';
        c.selectionStatus = meta.selectionStatus || '';
        c.isAutoExempt =
          c.courseType.includes('免听') || c.selectionStatus.includes('免听');
      }
    }

    // Sort cleanly by dayOfWeek, startPeriod, name
    courses.sort((a, b) => {
      if (a.dayOfWeek !== b.dayOfWeek) return a.dayOfWeek - b.dayOfWeek;
      if (a.startPeriod !== b.startPeriod) return a.startPeriod - b.startPeriod;
      return a.name.localeCompare(b.name, 'zh-CN');
    });

    return { courses, unslottedCourses };
  }

  /**
   * Compute Semester Week 1 Monday (YYYY-MM-DD) from current teaching week `currentWeek`
   * and current week's Monday `MM-DD` label (e.g., "11-30") using closest year to `referenceDate`.
   */
  function computeSemesterStartMonday(currentWeek, mondayMonthDay, referenceDate) {
    const wk = parseInt(currentWeek, 10);
    if (isNaN(wk) || wk < 1 || wk > 30) return null;
    const mdMatch = String(mondayMonthDay || '').match(/(\d{1,2})-(\d{1,2})/);
    if (!mdMatch) return null;

    const month = parseInt(mdMatch[1], 10);
    const day = parseInt(mdMatch[2], 10);
    const ref = referenceDate ? new Date(referenceDate) : new Date();
    const refYear = ref.getFullYear();

    // Choose year in [refYear-1, refYear, refYear+1] closest to ref date
    let bestDate = null;
    let bestDiff = Infinity;
    for (const y of [refYear - 1, refYear, refYear + 1]) {
      const candidate = new Date(Date.UTC(y, month - 1, day));
      const diff = Math.abs(candidate.getTime() - ref.getTime());
      if (diff < bestDiff) {
        bestDiff = diff;
        bestDate = candidate;
      }
    }
    if (!bestDate) return null;

    const startMs = bestDate.getTime() - (wk - 1) * 7 * 86400 * 1000;
    const startDate = new Date(startMs);
    const yyyy = startDate.getUTCFullYear();
    const mm = String(startDate.getUTCMonth() + 1).padStart(2, '0');
    const dd = String(startDate.getUTCDate()).padStart(2, '0');
    return `${yyyy}-${mm}-${dd}`;
  }

  /**
   * Extract calendar metadata (currentWeek, totalWeeks, startMonday, semesterName)
   * from PC portal homepage (`homes.action` -> `#frmDesk`).
   */
  function extractCalendarFromHomesDocument(doc, referenceDate) {
    try {
      const docsToSearch = [doc];
      const frmDesk = doc.getElementById('frmDesk');
      if (frmDesk && frmDesk.contentDocument) {
        docsToSearch.push(frmDesk.contentDocument);
      }

      for (const d of docsToSearch) {
        const sel = d.getElementById('jxz');
        if (!sel) continue;

        const currentWeek = parseInt(sel.value, 10);
        const options = Array.from(sel.querySelectorAll('option'));
        const maxOpt = options.reduce((acc, o) => {
          const v = parseInt(o.value, 10);
          return !isNaN(v) && v > acc ? v : acc;
        }, 20);

        const bodyText = d.body ? d.body.textContent || '' : '';
        // Look for "一 11-30" or "一\n11-30"
        const monMatch = bodyText.match(/一\s*(\d{1,2}-\d{1,2})/);
        const startMonday = monMatch
          ? computeSemesterStartMonday(currentWeek, monMatch[1], referenceDate)
          : null;

        const semMatch = bodyText.match(/(\d{4}-\d{4}学年第[一二]学期)/);
        return {
          currentWeek: isNaN(currentWeek) ? null : currentWeek,
          totalWeeks: maxOpt || 20,
          startMonday,
          semesterName: semMatch ? semMatch[1] : null,
        };
      }
    } catch (_) {
      // Cross-origin or iframe still loading
    }
    return null;
  }

  /**
   * High-level WebView state probe called repeatedly by Flutter during sync.
   * Returns a JSON-serializable state object describing current progress.
   *
   * Version 2026.12.06.2: Stays inside `homes.action` and clicks the native
   * `教学安排` (S203) menu item so Kingo's Referer/frame check always passes,
   * then reads `#frmDesk -> #frame_1 -> #frmReport` in-place.
   */
  function findNestedReportDocument(rootDoc) {
    try {
      const frmDesk = rootDoc.getElementById('frmDesk');
      const deskDoc = frmDesk && frmDesk.contentDocument;
      if (!deskDoc) return { semesterName: null, reportDoc: null, frame1Doc: null };

      const frame1 = deskDoc.getElementById('frame_1');
      const frame1Doc = frame1 && frame1.contentDocument;
      if (!frame1Doc) return { semesterName: null, reportDoc: null, frame1Doc: null };

      let semesterName = null;
      const semSel = frame1Doc.querySelector(
        'select[name*="xnxq"], select#sel_xnxq, select'
      );
      if (semSel && semSel.selectedOptions && semSel.selectedOptions[0]) {
        const txt = semSel.selectedOptions[0].textContent.trim();
        if (txt.includes('学年')) semesterName = txt;
      }

      const frmReport = frame1Doc.getElementById('frmReport');
      const reportDoc = frmReport && frmReport.contentDocument;
      return { semesterName, reportDoc, frame1Doc };
    } catch (_) {
      return { semesterName: null, reportDoc: null, frame1Doc: null };
    }
  }

  function clickTeachingArrangementMenu(rootDoc) {
    try {
      const menuItem =
        rootDoc.querySelector('#accordion li.menu-item[data-code="S203"]') ||
        rootDoc.querySelector('li.menu-item[title="教学安排"]');
      if (menuItem) {
        menuItem.click();
        return true;
      }
      // Fallback: match by visible text
      const items = Array.from(rootDoc.querySelectorAll('li.menu-item, li, a'));
      const byText = items.find((el) =>
        (el.textContent || '').replace(/\s+/g, '').includes('教学安排')
      );
      if (byText) {
        byText.click();
        return true;
      }
    } catch (_) {
      // Ignore click errors while DOM is settling
    }
    return false;
  }

  function getExamUrl(urls) {
    if (urls && urls.pcExamUrl) return urls.pcExamUrl;
    const prefix = (urls && urls.pcOriginPrefix) || '';
    return prefix
      ? `${prefix.replace(/\/+$/, '')}/student/ksap.ksapb.html?menucode=S20403&bqflag=1`
      : '';
  }

  function pad2(n) {
    return String(n).padStart(2, '0');
  }

  /**
   * Parse Kingo exam time text such as:
   *   "2026-07-07(19周 星期二)08:40-09:40"
   *   "2026-03-22(3周 星期日)10:00-11:40"
   */
  function parseExamTime(rawTime) {
    const text = String(rawTime || '').replace(/\s+/g, ' ').trim();
    if (!text) {
      return {
        rawTime: '',
        date: '',
        weekText: '',
        weekdayText: '',
        startTime: '',
        endTime: '',
      };
    }

    const full = text.match(
      /(\d{4})-(\d{1,2})-(\d{1,2})\s*(?:[（(]\s*([^（）()\s]+)?\s*([^（）()]*?)\s*[）)])?\s*(\d{1,2}):(\d{2})\s*[-~～至—]+\s*(\d{1,2}):(\d{2})/
    );
    if (full) {
      return {
        rawTime: text,
        date: `${full[1]}-${pad2(full[2])}-${pad2(full[3])}`,
        weekText: (full[4] || '').trim(),
        weekdayText: (full[5] || '').trim(),
        startTime: `${pad2(full[6])}:${full[7]}`,
        endTime: `${pad2(full[8])}:${full[9]}`,
      };
    }

    const dateOnly = text.match(/(\d{4})-(\d{1,2})-(\d{1,2})/);
    return {
      rawTime: text,
      date: dateOnly ? `${dateOnly[1]}-${pad2(dateOnly[2])}-${pad2(dateOnly[3])}` : '',
      weekText: '',
      weekdayText: '',
      startTime: '',
      endTime: '',
    };
  }

  function parseExamLocation(rawLocation) {
    const text = String(rawLocation || '').replace(/\s+/g, ' ').trim();
    if (!text) {
      return { location: '', campus: '', room: '' };
    }
    const tokens = text.split(' ').filter(Boolean);
    const campus = tokens.length > 1 && tokens[0].endsWith('校区') ? tokens[0] : '';
    let rest = campus ? tokens.slice(1) : tokens.slice();
    // Kingo formats locations as "<校区> <教学楼> <教学楼+教室> [附加说明]"
    // e.g. "星湖校区 明辨楼 明辨楼113 阶梯课室" -> room "明辨楼113 阶梯课室"
    // e.g. "大旺校区 孵化器楼六幢 孵化器楼6-407" -> room "孵化器楼6-407"
    if (rest.length >= 2) {
      const building = rest[0];
      const roomHead = rest[1];
      if (
        roomHead.startsWith(building) ||
        (building.length >= 2 && roomHead.startsWith(building.slice(0, 2)))
      ) {
        rest = rest.slice(1);
      }
    }
    const room = rest.length > 0 ? rest.join(' ') : text;
    return { location: text, campus, room };
  }

  /**
   * Parse Kingo exam schedule report document (`ksap.ksapb_date.jsp`).
   * Dynamically locates columns by header text rather than hardcoded indices.
   */
  function parseKingoExamDocument(doc, meta) {
    const info = meta || {};
    let semesterName = (info.semesterName || '').trim();
    let roundName = (info.roundName || '').trim();
    const semesterCode = (info.semesterCode || '').trim();
    const roundCode = (info.roundCode || '').trim();

    try {
      const bodyText = doc && doc.body ? doc.body.textContent || '' : '';
      if (!semesterName && doc && doc.querySelector) {
        const titleSub = doc.querySelector('.title div');
        if (titleSub) semesterName = (titleSub.textContent || '').trim();
      }
      if (!roundName && bodyText) {
        const roundMatch = bodyText.match(/考试轮次[:：]\s*([^\r\n]+)/);
        if (roundMatch) {
          roundName = roundMatch[1].replace(/考试人[:：].*$/, '').trim();
        }
      }
      if (bodyText.includes('没有检索到记录')) {
        return {
          exams: [],
          isEmpty: true,
          semesterCode,
          semesterName,
          roundCode,
          roundName,
        };
      }
    } catch (_) {
      // Ignore optional metadata lookup errors
    }

    const tables = doc ? Array.from(doc.querySelectorAll('table')) : [];
    let examTable = null;
    let colIdx = null;

    // Iterate from innermost (last) table backwards so an outer layout wrapper table
    // never hijacks the inner exam report table.
    for (let t = tables.length - 1; t >= 0; t--) {
      const tbl = tables[t];
      const rows = Array.from(tbl.querySelectorAll('tr'));
      for (const row of rows) {
        const cells = Array.from(row.querySelectorAll('td, th')).map((c) =>
          (c.textContent || '').replace(/\s+/g, '').trim()
        );
        if (cells.length < 3 || cells.length > 15) continue;
        const courseIdx = cells.findIndex(
          (h) => h.length <= 20 && (h === '课程' || h.includes('课程'))
        );
        const timeIdx = cells.findIndex(
          (h) => h.length <= 20 && h.includes('考试时间')
        );
        if (courseIdx !== -1 && timeIdx !== -1) {
          examTable = tbl;
          colIdx = {
            course: courseIdx,
            credits: cells.findIndex((h) => h.length <= 20 && h.includes('学分')),
            time: timeIdx,
            location: cells.findIndex(
              (h) => h.length <= 20 && (h.includes('考试地点') || h.includes('地点'))
            ),
            seat: cells.findIndex((h) => h.length <= 20 && h.includes('座位')),
          };
          break;
        }
      }
      if (examTable) break;
    }

    if (!examTable || !colIdx) {
      return {
        exams: [],
        isEmpty: true,
        semesterCode,
        semesterName,
        roundCode,
        roundName,
      };
    }

    const exams = [];
    const seen = new Set();
    const tbody = examTable.querySelector && examTable.querySelector('tbody');
    const dataRows = tbody
      ? Array.from(tbody.querySelectorAll('tr'))
      : Array.from(examTable.querySelectorAll('tr'));

    for (const row of dataRows) {
      const cells = Array.from(row.querySelectorAll('td')).map((c) =>
        (c.textContent || '').replace(/\s+/g, ' ').trim()
      );
      if (cells.length <= Math.max(colIdx.course, colIdx.time)) continue;

      const rawCourse = cells[colIdx.course] || '';
      if (!rawCourse || rawCourse === '课程') continue;

      const codeMatch = rawCourse.match(/^\[([^\]]+)\](.*)$/);
      const courseCode = codeMatch ? codeMatch[1].trim() : '';
      const courseName = (codeMatch ? codeMatch[2] : rawCourse).trim();
      if (!courseName) continue;

      const credits = colIdx.credits >= 0 ? (cells[colIdx.credits] || '') : '';
      const rawTime = colIdx.time >= 0 ? (cells[colIdx.time] || '') : '';
      const rawLoc = colIdx.location >= 0 ? (cells[colIdx.location] || '') : '';
      const seatNo = colIdx.seat >= 0 ? (cells[colIdx.seat] || '') : '';

      const timeInfo = parseExamTime(rawTime);
      const locInfo = parseExamLocation(rawLoc);
      const id = [
        semesterCode,
        roundCode,
        courseCode || courseName,
        timeInfo.date,
        timeInfo.startTime,
      ].join('|');

      if (seen.has(id)) continue;
      seen.add(id);

      exams.push({
        id,
        semesterCode,
        semesterName,
        roundCode,
        roundName,
        courseCode,
        courseName,
        credits,
        rawTime: timeInfo.rawTime,
        date: timeInfo.date,
        weekText: timeInfo.weekText,
        weekdayText: timeInfo.weekdayText,
        startTime: timeInfo.startTime,
        endTime: timeInfo.endTime,
        location: locInfo.location,
        campus: locInfo.campus,
        room: locInfo.room,
        seatNo,
      });
    }

    return {
      exams,
      isEmpty: exams.length === 0,
      semesterCode,
      semesterName,
      roundCode,
      roundName,
    };
  }

  function delayMs(ms) {
    return new Promise((resolve) => setTimeout(resolve, ms));
  }

  function selectOptionValue(sel, value) {
    if (!sel) return;
    const target = String(value == null ? '' : value);
    const opts = Array.from(sel.options || []);
    let matchedIdx = -1;
    for (let i = 0; i < opts.length; i++) {
      if (String(opts[i].value || '') === target || String(opts[i].value || '').trim() === target.trim()) {
        matchedIdx = i;
        opts[i].selected = true;
      } else {
        opts[i].selected = false;
      }
    }
    if (matchedIdx >= 0) {
      sel.selectedIndex = matchedIdx;
      sel.value = opts[matchedIdx].value;
    } else {
      sel.value = target;
    }
  }

  function dispatchChangeEvent(el, doc, win) {
    if (!el) return;
    try {
      if (win && typeof win.Event === 'function') {
        el.dispatchEvent(new win.Event('change', { bubbles: true }));
        return;
      }
    } catch (_) {}
    try {
      if (doc && typeof doc.createEvent === 'function') {
        const ev = doc.createEvent('HTMLEvents');
        ev.initEvent('change', true, false);
        el.dispatchEvent(ev);
        return;
      }
    } catch (_) {}
    try {
      el.dispatchEvent(new Event('change', { bubbles: true }));
    } catch (_) {}
  }

  function submitExamReportAndWait(doc, frmReport, btnQry, actionForm) {
    return new Promise((resolve) => {
      let settled = false;
      const done = () => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        if (frmReport && frmReport.removeEventListener) {
          frmReport.removeEventListener('load', onLoad);
        }
        resolve();
      };
      const onLoad = () => setTimeout(done, 120);
      const timer = setTimeout(done, 6000);
      if (frmReport && frmReport.addEventListener) {
        frmReport.addEventListener('load', onLoad);
      }
      try {
        if (btnQry && typeof btnQry.click === 'function') {
          btnQry.click();
        } else if (actionForm) {
          actionForm.action = 'ksap.ksapb_date.jsp';
          actionForm.target = 'frmReport';
          actionForm.method = 'post';
          actionForm.submit();
        } else {
          done();
        }
      } catch (_) {
        done();
      }
    });
  }

  function decodeExamHtmlBuffer(buf, contentType) {
    const ct = String(contentType || '').toLowerCase();
    const enc = ct.includes('utf-8') || ct.includes('utf8') ? 'utf-8' : 'gb18030';
    try {
      return new TextDecoder(enc).decode(buf);
    } catch (_) {
      try {
        return new TextDecoder('gbk').decode(buf);
      } catch (__) {
        return new TextDecoder('utf-8').decode(buf);
      }
    }
  }

  async function fetchExamRoundParsed(doc, win, actionForm, meta) {
    if (typeof win.fetch !== 'function' || typeof win.DOMParser !== 'function') {
      return null;
    }
    const baseHref = (doc && doc.baseURI) || (win.location && win.location.href) || '';
    const postUrl = new win.URL('ksap.ksapb_date.jsp', baseHref).href;
    const params = new win.URLSearchParams();
    if (actionForm && typeof win.FormData === 'function') {
      const fd = new win.FormData(actionForm);
      fd.forEach((v, k) => params.set(k, String(v)));
    }
    params.set('xnxq', meta.semesterCode);
    params.set('kslc', meta.roundCode);
    // Kingo's DoSubmit() populates hidden xn/xq/title/menucode_current before posting;
    // fill them here so the fast fetch path does not submit blank xn/xq.
    const xnxqMatch = String(meta.semesterCode || '').match(/^(\d{4})[-]?(\d+)$/);
    if (xnxqMatch) {
      if (!String(params.get('xn') || '').trim()) params.set('xn', xnxqMatch[1]);
      if (!String(params.get('xq') || '').trim()) params.set('xq', xnxqMatch[2]);
    }
    if (!String(params.get('menucode_current') || '').trim()) {
      params.set('menucode_current', 'S20403');
    }
    if (meta.semesterName && !String(params.get('title') || '').trim()) {
      params.set('title', meta.semesterName);
    }

    const ctrl = typeof win.AbortController === 'function' ? new win.AbortController() : null;
    const timer = ctrl ? setTimeout(() => ctrl.abort(), 4500) : null;
    try {
      const res = await win.fetch(postUrl, {
        method: 'POST',
        credentials: 'include',
        headers: { 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8' },
        body: params.toString(),
        signal: ctrl ? ctrl.signal : undefined,
      });
      if (!res.ok) return null;
      const buf = await res.arrayBuffer();
      const html = decodeExamHtmlBuffer(buf, res.headers && res.headers.get('content-type'));
      if (
        !html ||
        (!html.includes('没有检索到记录') &&
          !html.includes('考试时间') &&
          !html.includes('广东工商'))
      ) {
        return null;
      }
      const parsedDoc = new win.DOMParser().parseFromString(html, 'text/html');
      const parsed = parseKingoExamDocument(parsedDoc, meta);
      // Do not trust an empty result from the blind fetch shortcut (hidden fields
      // populated by Kingo's DoSubmit may differ); fall back to native btnQry.click().
      if (!parsed || !parsed.exams || parsed.exams.length === 0) {
        return null;
      }
      return parsed;
    } catch (_) {
      return null;
    } finally {
      if (timer) clearTimeout(timer);
    }
  }

  function startExamScrapeTask(doc, targetWin, stateWin) {
    const win = targetWin || window;
    const hostWin = stateWin || win;
    if (hostWin.__GDBTU_EXAM_TASK_STARTED__) return;
    hostWin.__GDBTU_EXAM_TASK_STARTED__ = true;
    hostWin.__GDBTU_EXAM_PROGRESS__ = { message: '正在读取考试学期列表...' };

    (async () => {
      const origAlert = win.alert;
      const allExams = [];
      const seenExamIds = new Set();
      let semesters = [];

      try {
        win.alert = function (msg) {
          hostWin.__GDBTU_LAST_EXAM_ALERT__ = String(msg || '');
        };

        const xnxqSel = doc.getElementById('xnxq');
        const kslcSel = doc.getElementById('kslc');
        const frmReport = doc.getElementById('frmReport');
        const btnQry = doc.getElementById('btnQry');
        const actionForm = doc.getElementById('ActionForm');

        if (!xnxqSel || !kslcSel || !frmReport) {
          throw new Error('考试查询表单尚未加载完成');
        }

        // Wait if #xnxq only has the initial blank <option value=""> while getDropLists.action loads.
        const semWaitStart = Date.now();
        while (!hasRealSemesterOptions(xnxqSel) && Date.now() - semWaitStart < 3500) {
          await delayMs(80);
        }

        const allSemesters = Array.from(xnxqSel.options)
          .filter((o) => String(o.value || '').trim().length > 0)
          .map((o) => ({
            code: String(o.value).trim(),
            name: String(o.textContent || o.value).trim(),
          }))
          .sort((a, b) => b.code.localeCompare(a.code));

        // Only query the current/latest semester so exam refresh stays fast.
        semesters = allSemesters.slice(0, 1);
        const deadlineAt = Date.now() + 24000;

        for (const sem of semesters) {
          if (Date.now() > deadlineAt) break;
          hostWin.__GDBTU_EXAM_PROGRESS__ = {
            semesterName: sem.name,
            message: `正在获取 ${sem.name} 考试轮次...`,
          };

          const collectRounds = () =>
            Array.from(kslcSel.options || [])
              .filter((o) => String(o.value || '').trim().length > 0)
              .map((o) => ({
                code: String(o.value).trim(),
                name: String(o.textContent || o.value).trim(),
              }));

          let rounds = [];
          const alreadySelected = String(xnxqSel.value || '').trim() === sem.code;
          if (alreadySelected && kslcSel.options && kslcSel.options.length > 0) {
            rounds = collectRounds();
          }

          // Kingo's ksap.ksapb.html $(function(){ cGrade(); }) may already be in flight
          if (alreadySelected && rounds.length === 0) {
            const preWaitStart = Date.now();
            while (Date.now() - preWaitStart < 240 && Date.now() < deadlineAt) {
              await delayMs(60);
              rounds = collectRounds();
              if (rounds.length > 0) {
                await delayMs(40);
                rounds = collectRounds();
                break;
              }
            }
          }

          if (rounds.length === 0) {
            kslcSel.innerHTML = '';
            selectOptionValue(xnxqSel, sem.code);
            dispatchChangeEvent(xnxqSel, doc, win);

            const waitStart = Date.now();
            let retriedCGrade = false;
            // Wait up to 6000ms for getDropLists.action over WebVPN; do NOT break early
            // just because Kingo inserted a blank <option value=""> while AJAX is in flight.
            while (Date.now() - waitStart < 6000 && Date.now() < deadlineAt) {
              rounds = collectRounds();
              if (rounds.length > 0) {
                await delayMs(80);
                rounds = collectRounds();
                break;
              }
              if (!retriedCGrade && Date.now() - waitStart > 1600) {
                retriedCGrade = true;
                try {
                  if (typeof win.cGrade === 'function') {
                    win.cGrade();
                  } else if (typeof xnxqSel.onchange === 'function') {
                    xnxqSel.onchange();
                  }
                } catch (_) {}
              }
              await delayMs(80);
            }
          }

          if (rounds.length === 0) continue;

          // Prioritize final exam rounds first so native DoSubmit hits the primary schedule immediately.
          rounds.sort((a, b) => {
            const rank = (r) =>
              r.name.includes('期末') ? 0 : r.name.includes('期中') ? 1 : 2;
            return rank(a) - rank(b);
          });

          hostWin.__GDBTU_EXAM_PROGRESS__ = {
            semesterName: sem.name,
            message: `正在读取 ${rounds.length} 个考试轮次...`,
          };

          // Fast path: concurrent same-origin fetch() without iframe reloads
          const fastResults = await Promise.all(
            rounds.map((round) =>
              fetchExamRoundParsed(doc, win, actionForm, {
                semesterCode: sem.code,
                semesterName: sem.name,
                roundCode: round.code,
                roundName: round.name,
              })
            )
          );

          for (let i = 0; i < rounds.length; i++) {
            const round = rounds[i];
            let parsed = fastResults[i];
            if (!parsed) {
              if (Date.now() > deadlineAt) break;
              hostWin.__GDBTU_EXAM_PROGRESS__ = {
                semesterName: sem.name,
                roundName: round.name,
                message: `正在读取 ${round.name || sem.name}...`,
              };
              if (String(xnxqSel.value || '').trim() !== sem.code) {
                selectOptionValue(xnxqSel, sem.code);
              }
              selectOptionValue(kslcSel, round.code);
              dispatchChangeEvent(kslcSel, doc, win);
              hostWin.__GDBTU_LAST_EXAM_ALERT__ = '';
              await submitExamReportAndWait(doc, frmReport, btnQry, actionForm);
              const reportDoc = frmReport.contentDocument;
              if (reportDoc) {
                parsed = parseKingoExamDocument(reportDoc, {
                  semesterCode: sem.code,
                  semesterName: sem.name,
                  roundCode: round.code,
                  roundName: round.name,
                });
              }
            }
            if (parsed) {
              for (const ex of parsed.exams) {
                if (!seenExamIds.has(ex.id)) {
                  seenExamIds.add(ex.id);
                  allExams.push(ex);
                }
              }
            }
          }
        }

        hostWin.__GDBTU_EXAM_RESULT__ = {
          stage: 'EXAM_DONE',
          exams: allExams,
          semesters,
          elapsedMs: Date.now() - (hostWin.__GDBTU_EXAM_FLOW_START__ || Date.now()),
        };
      } catch (err) {
        hostWin.__GDBTU_EXAM_RESULT__ = {
          stage: 'EXAM_ERROR',
          error: String((err && err.message) || err || 'UNKNOWN'),
          exams: allExams,
          semesters,
        };
      } finally {
        win.alert = origAlert;
      }
    })();
  }

  function clickExamArrangementMenu(rootDoc) {
    try {
      const menuItem =
        rootDoc.querySelector('#accordion li.menu-item[data-code="S204"]') ||
        rootDoc.querySelector('li.menu-item[title="课程考试"]');
      if (menuItem) {
        menuItem.click();
        return true;
      }
      const items = Array.from(rootDoc.querySelectorAll('li.menu-item, li, a'));
      const byText = items.find((el) =>
        (el.textContent || '').replace(/\s+/g, '').includes('课程考试')
      );
      if (byText) {
        byText.click();
        return true;
      }
    } catch (_) {
      // Ignore click errors while DOM is settling
    }
    return false;
  }

  function hasRealSemesterOptions(xnxq) {
    if (!xnxq || !xnxq.options) return false;
    return Array.from(xnxq.options).some(
      (o) => String(o.value || '').trim().length > 0
    );
  }

  function isExamFormDocReady(d) {
    if (!d) return false;
    const xnxq = d.getElementById('xnxq');
    const kslc = d.getElementById('kslc');
    return Boolean(xnxq && kslc && hasRealSemesterOptions(xnxq));
  }

  function findExamFrameInDesk(rootDoc) {
    try {
      // 1. Check fast hidden loader iframe directly inside homes.action first
      const fastLoader = rootDoc.getElementById('__gdbtu_exam_loader__');
      if (fastLoader) {
        try {
          const ld = fastLoader.contentDocument;
          const lHref = String((ld && ld.location && ld.location.href) || '');
          const lTitle = String((ld && ld.title) || '');
          if (lHref.includes('/cas/login') || lTitle.includes('统一身份认证')) {
            return {
              frmDesk: rootDoc.getElementById('frmDesk'),
              deskDoc: null,
              deskHref: '',
              examDoc: null,
              examWin: null,
              loaderNeedsLogin: true,
              loaderHref: lHref,
            };
          }
          if (isExamFormDocReady(ld)) {
            return {
              frmDesk: rootDoc.getElementById('frmDesk'),
              deskDoc: null,
              deskHref: lHref,
              examDoc: ld,
              examWin: fastLoader.contentWindow || window,
            };
          }
        } catch (_) {}
      }

      // 2. Fallback: inspect #frmDesk and any child iframes inside teacherstudentmenu.jsp
      const frmDesk = rootDoc.getElementById('frmDesk');
      const deskDoc = frmDesk && frmDesk.contentDocument;
      if (!deskDoc) {
        return { frmDesk: null, deskDoc: null, deskHref: '', examDoc: null, examWin: null };
      }
      let deskHref = '';
      try {
        deskHref = String((deskDoc.location && deskDoc.location.href) || '');
      } catch (_) {}

      if (isExamFormDocReady(deskDoc)) {
        return {
          frmDesk,
          deskDoc,
          deskHref,
          examDoc: deskDoc,
          examWin: frmDesk.contentWindow || window,
        };
      }

      const iframes = Array.from(deskDoc.querySelectorAll('iframe'));
      for (const fr of iframes) {
        try {
          const d = fr.contentDocument;
          if (isExamFormDocReady(d)) {
            return {
              frmDesk,
              deskDoc,
              deskHref,
              examDoc: d,
              examWin: fr.contentWindow || window,
            };
          }
        } catch (_) {}
      }
      return { frmDesk, deskDoc, deskHref, examDoc: null, examWin: null };
    } catch (_) {
      return { frmDesk: null, deskDoc: null, deskHref: '', examDoc: null, examWin: null };
    }
  }

  function runInPlaceExamStep(rootDoc, rootWin) {
    rootWin.__GDBTU_EXAM_FLOW_START__ = rootWin.__GDBTU_EXAM_FLOW_START__ || Date.now();
    const elapsedMs = () => Date.now() - rootWin.__GDBTU_EXAM_FLOW_START__;

    if (rootWin.__GDBTU_EXAM_RESULT__) {
      const res = Object.assign({}, rootWin.__GDBTU_EXAM_RESULT__);
      if (rootWin.__GDBTU_ALL_TIMETABLE__) {
        res.courses = rootWin.__GDBTU_ALL_TIMETABLE__.courses;
        res.unslottedCourses = rootWin.__GDBTU_ALL_TIMETABLE__.unslottedCourses;
        res.semesterName = rootWin.__GDBTU_ALL_TIMETABLE__.semesterName;
      }
      return res;
    }

    const found = findExamFrameInDesk(rootDoc);
    if (found.loaderNeedsLogin) {
      try {
        const el = rootDoc.getElementById('__gdbtu_exam_loader__');
        if (el && el.parentNode) el.parentNode.removeChild(el);
      } catch (_) {}
      return { stage: 'LOGIN_REQUIRED', href: found.loaderHref || '' };
    }

    if (found.examDoc && found.examWin) {
      startExamScrapeTask(found.examDoc, found.examWin, rootWin);
      return {
        stage: 'WAITING_EXAMS',
        progress: rootWin.__GDBTU_EXAM_PROGRESS__ || {
          message: '正在查询考试安排...',
          elapsedMs: elapsedMs(),
        },
      };
    }

    if (rootDoc.readyState === 'loading' || !rootDoc.body) {
      return {
        stage: 'WAITING_EXAMS',
        progress: { message: '等待教务框架初始化...', elapsedMs: elapsedMs() },
      };
    }

    // Fast path: mount a tiny same-origin hidden iframe directly to ksap.ksapb.html
    // so we skip homepage.jsp, S204 teacherstudentmenu.jsp, and the default S20402 tab.
    if (!rootWin.__GDBTU_EXAM_LOADER_FAILED__) {
      let loader = rootDoc.getElementById('__gdbtu_exam_loader__');
      if (!loader) {
        try {
          const directExamUrl = new rootWin.URL(
            '../student/ksap.ksapb.html?menucode=S20403&bqflag=1',
            rootWin.location.href
          ).href;
          loader = rootDoc.createElement('iframe');
          loader.id = '__gdbtu_exam_loader__';
          loader.src = directExamUrl;
          loader.style.cssText =
            'position:fixed;width:1px;height:1px;opacity:0;pointer-events:none;border:0;left:-9999px;top:-9999px;';
          rootDoc.body.appendChild(loader);
          rootWin.__GDBTU_EXAM_LOADER_AT__ = Date.now();
          return {
            stage: 'WAITING_EXAMS',
            progress: { message: '正在直连加载考试安排表...', elapsedMs: elapsedMs() },
          };
        } catch (_) {
          rootWin.__GDBTU_EXAM_LOADER_FAILED__ = true;
        }
      } else {
        const loaderElapsed = Date.now() - (rootWin.__GDBTU_EXAM_LOADER_AT__ || Date.now());
        if (loaderElapsed < 6000) {
          return {
            stage: 'WAITING_EXAMS',
            progress: { message: '正在读取考试安排表...', elapsedMs: elapsedMs() },
          };
        }
        // Fallback safety net if direct iframe timed out or was blocked
        rootWin.__GDBTU_EXAM_LOADER_FAILED__ = true;
      }
    }

    // Fallback path: wait until homes.action & homepage.jsp finish binding menu click listeners
    if (rootDoc.readyState !== 'complete') {
      return {
        stage: 'WAITING_EXAMS',
        progress: { message: '等待教务框架初始化...', elapsedMs: elapsedMs() },
      };
    }

    const stillOnHomepage =
      !found.deskHref ||
      found.deskHref.includes('homepage.jsp') ||
      found.deskHref === 'about:blank';

    // Only click S204 while #frmDesk is still on homepage.jsp (never interrupt once navigated!)
    if (stillOnHomepage) {
      const now = Date.now();
      const lastClickAt = rootWin.__GDBTU_S204_AT__ || 0;
      if (!rootWin.__GDBTU_CLICKED_S204__ || now - lastClickAt > 2500) {
        if (clickExamArrangementMenu(rootDoc)) {
          rootWin.__GDBTU_CLICKED_S204__ = true;
          rootWin.__GDBTU_S204_AT__ = now;
        }
      }
      return {
        stage: 'WAITING_EXAMS',
        progress: { message: '正在进入课程考试菜单...', elapsedMs: elapsedMs() },
      };
    }

    if (found.deskDoc && found.deskDoc.readyState === 'complete') {
      const now = Date.now();
      const lastKsapAt = rootWin.__GDBTU_KSAP_AT__ || 0;
      if (!rootWin.__GDBTU_CLICKED_KSAP__ || now - lastKsapAt > 1800) {
        const ksapLink =
          found.deskDoc.querySelector('a[title="考试安排表"]') ||
          found.deskDoc.querySelector('a[onclick*="S20403"]') ||
          Array.from(found.deskDoc.querySelectorAll('a')).find((el) =>
            (el.textContent || '').replace(/\s+/g, '').includes('考试安排表')
          );
        if (ksapLink) {
          ksapLink.click();
          rootWin.__GDBTU_CLICKED_KSAP__ = true;
          rootWin.__GDBTU_KSAP_AT__ = now;
          return {
            stage: 'WAITING_EXAMS',
            progress: { message: '已打开考试安排表，等待加载...', elapsedMs: elapsedMs() },
          };
        }
      }
    }

    return {
      stage: 'WAITING_EXAMS',
      progress: {
        message: '正在加载考试安排页...',
        deskHref: found.deskHref || '',
        readyState: rootDoc.readyState || '',
        elapsedMs: elapsedMs(),
      },
    };
  }

  /**
   * Semester-specific school schedule adjustment hotfix:
   * For 2026-2027学年第一学期, Week 19 Mon–Wed follows Week 5 Mon–Wed classes
   * (school did not sync Week 19 into Kingo timetable).
   * Clones matching Week-5 Mon–Wed slots as standalone Week-19 entries so
   * existing synced course IDs and user tweaks stay untouched, and skips any
   * course slot that already includes Week 19 natively.
   */
  function applySemesterAdjustments(courses, semesterName, calendar) {
    if (!Array.isArray(courses) || courses.length === 0) return courses;
    const sem = String(
      semesterName || (calendar && calendar.semesterName) || ''
    );
    const startMonday = String((calendar && calendar.startMonday) || '');
    const is2026Term1 =
      sem.includes('2026-2027学年第一学期') || startMonday === '2026-08-31';
    if (!is2026Term1) return courses;

    const existingWeek19Slots = new Set();
    for (const c of courses) {
      if (Array.isArray(c.weeks) && c.weeks.includes(19)) {
        existingWeek19Slots.add(
          `${c.name}|${c.dayOfWeek}|${c.startPeriod}|${c.endPeriod}`
        );
      }
    }

    const cloned = [];
    for (const c of courses) {
      if (
        c.dayOfWeek >= 1 &&
        c.dayOfWeek <= 3 &&
        Array.isArray(c.weeks) &&
        c.weeks.includes(5) &&
        !c.weeks.includes(19)
      ) {
        const slotKey = `${c.name}|${c.dayOfWeek}|${c.startPeriod}|${c.endPeriod}`;
        if (existingWeek19Slots.has(slotKey)) continue;
        existingWeek19Slots.add(slotKey);
        cloned.push({
          ...c,
          weeks: [19],
          weeksText: '19周（第5周调课）',
        });
      }
    }
    return cloned.length ? courses.concat(cloned) : courses;
  }

  function extractSemesterNameFromDoc(doc) {
    try {
      const text = (doc && doc.body && doc.body.textContent) || '';
      const m = text.match(/(\d{4}-\d{4}学年第[一二]学期)/);
      return m ? m[1] : null;
    } catch (_) {
      return null;
    }
  }

  function probeWebViewState(config, mode) {
    const syncMode = mode || 'timetable'; // 'timetable' | 'exam' | 'all'
    const href = String(window.location.href || '');
    const title = String(document.title || '');
    const urls = (config && config.urls) || {};

    // 1. Login page
    if (href.includes(urls.casLoginMarker || '/cas/login') || title.includes('统一身份认证')) {
      return { stage: 'LOGIN_REQUIRED', href };
    }

    // 2. WebVPN resource portal home -> redirect to PC Kingo CAS login
    if (
      href.includes('vpn.gdbtu.edu.cn') &&
      !href.includes('/https/') &&
      !href.includes('/http/')
    ) {
      return {
        stage: 'NAVIGATE',
        url: urls.pcCasLoginUrl,
        reason: 'Logged into WebVPN portal, jumping to PC Kingo CAS SSO',
      };
    }

    // 2b. Fallback if exam schedule page (`ksap.ksapb.html`) was opened directly
    if (href.includes(urls.pcExamMarker || 'ksap.ksapb.html')) {
      const xnxqSel = document.getElementById('xnxq');
      if (!hasRealSemesterOptions(xnxqSel)) {
        return { stage: 'WAITING_EXAMS', progress: { message: '正在加载考试查询页...' } };
      }
      if (window.__GDBTU_EXAM_RESULT__) {
        return window.__GDBTU_EXAM_RESULT__;
      }
      startExamScrapeTask(document, window, window);
      return {
        stage: 'WAITING_EXAMS',
        progress: window.__GDBTU_EXAM_PROGRESS__ || { message: '正在查询考试安排...' },
      };
    }

    // 3. PC portal home (`homes.action`):
    //    Stay inside `homes.action` for BOTH timetable (S203) and exams (S204)
    //    so Kingo's Referer/frame check always passes without top-level redirect!
    if (href.includes(urls.pcHomeMarker || '/frame/homes.action')) {
      if (syncMode === 'exam') {
        return runInPlaceExamStep(document, window);
      }

      if (syncMode === 'all' && window.__GDBTU_ALL_TIMETABLE__) {
        return runInPlaceExamStep(document, window);
      }

      // Check if report is ALREADY loaded inside #frmDesk -> #frame_1 -> #frmReport
      const nested = findNestedReportDocument(document);
      if (nested.reportDoc && nested.reportDoc.querySelectorAll('table').length >= 2) {
        const parsed = parseKingoReportDocument(nested.reportDoc);
        if (parsed.courses.length > 0 || parsed.unslottedCourses.length > 0) {
          const semName =
            nested.semesterName ||
            extractSemesterNameFromDoc(nested.reportDoc) ||
            (window.__GDBTU_CALENDAR__ && window.__GDBTU_CALENDAR__.semesterName) ||
            null;
          const adjustedCourses = applySemesterAdjustments(
            parsed.courses,
            semName,
            window.__GDBTU_CALENDAR__
          );
          if (syncMode === 'all') {
            window.__GDBTU_ALL_TIMETABLE__ = {
              semesterName: semName,
              courses: adjustedCourses,
              unslottedCourses: parsed.unslottedCourses,
            };
            return runInPlaceExamStep(document, window);
          }
          return {
            stage: 'DONE',
            semesterName: semName,
            courses: adjustedCourses,
            unslottedCourses: parsed.unslottedCourses,
          };
        }
      }

      // If we haven't clicked S203 yet, first capture calendar from homepage.jsp
      if (!window.__GDBTU_CLICKED_S203__) {
        window.__GDBTU_HOME_TICKS__ = (window.__GDBTU_HOME_TICKS__ || 0) + 1;
        const calendar = extractCalendarFromHomesDocument(document);
        if (calendar && calendar.startMonday) {
          window.__GDBTU_CALENDAR__ = calendar;
          const clicked = clickTeachingArrangementMenu(document);
          if (clicked) {
            window.__GDBTU_CLICKED_S203__ = true;
          }
          // Return empty url so Flutter stores calendar without doing a top-level redirect!
          return {
            stage: 'CALENDAR_READY_NAVIGATE',
            calendar,
            url: '',
          };
        }

        // Wait up to 4 ticks for homepage.jsp calendar; then click S203 anyway
        if (window.__GDBTU_HOME_TICKS__ >= 4) {
          if (clickTeachingArrangementMenu(document)) {
            window.__GDBTU_CLICKED_S203__ = true;
            return { stage: 'WAITING_REPORT', href };
          }
        }
        return {
          stage: 'WAITING_HOMEPAGE',
          href,
          fallbackUrl: '',
        };
      }

      // Already clicked S203 -> wait for #frmDesk -> #frame_1 -> #frmReport to render
      // Also ensure 个人课表 tab is active if #frmDesk loaded but #frame_1 hasn't
      try {
        const frmDesk = document.getElementById('frmDesk');
        const deskDoc = frmDesk && frmDesk.contentDocument;
        if (deskDoc && !deskDoc.getElementById('frame_1') && !window.__GDBTU_CLICKED_KB__) {
          const kbLink = deskDoc.querySelector('a[title="个人课表"], a[href="#content_1"]');
          if (kbLink) {
            kbLink.click();
            window.__GDBTU_CLICKED_KB__ = true;
          }
        }
      } catch (_) {
        // Frame still loading
      }
      return { stage: 'WAITING_REPORT', href };
    }

    // 4. Direct timetable page (`xkjg.wdkb.jsp`) fallback if user navigated there manually
    if (href.includes(urls.pcTimetableMarker || 'xkjg.wdkb.jsp')) {
      let semesterName = null;
      const semSel =
        document.querySelector('select[name*="xnxq"], select#sel_xnxq, select');
      if (semSel && semSel.selectedOptions && semSel.selectedOptions[0]) {
        const txt = semSel.selectedOptions[0].textContent.trim();
        if (txt.includes('学年')) semesterName = txt;
      }

      const frmReport = document.getElementById('frmReport');
      if (frmReport && frmReport.contentDocument) {
        const reportDoc = frmReport.contentDocument;
        const parsed = parseKingoReportDocument(reportDoc);
        if (parsed.courses.length > 0 || parsed.unslottedCourses.length > 0) {
          const resolvedSem = semesterName || extractSemesterNameFromDoc(reportDoc);
          const adjustedCourses = applySemesterAdjustments(
            parsed.courses,
            resolvedSem,
            window.__GDBTU_CALENDAR__
          );
          return {
            stage: 'DONE',
            semesterName: resolvedSem,
            courses: adjustedCourses,
            unslottedCourses: parsed.unslottedCourses,
          };
        }
      }
      return { stage: 'WAITING_REPORT', href };
    }

    // 5. Direct report page (`wsxk.xskcb10319.jsp`) in case opened directly
    if (href.includes('wsxk.xskcb10319.jsp')) {
      const parsed = parseKingoReportDocument(document);
      if (parsed.courses.length > 0 || parsed.unslottedCourses.length > 0) {
        const resolvedSem = extractSemesterNameFromDoc(document);
        const adjustedCourses = applySemesterAdjustments(
          parsed.courses,
          resolvedSem,
          window.__GDBTU_CALENDAR__
        );
        return {
          stage: 'DONE',
          semesterName: resolvedSem,
          courses: adjustedCourses,
          unslottedCourses: parsed.unslottedCourses,
        };
      }
      return { stage: 'WAITING_REPORT', href };
    }

    return { stage: 'LOADING', href, title };
  }

  const api = {
    version: '2026.12.30.2',
    expandWeeks,
    parseCourseBlockHtml,
    parseKingoReportDocument,
    applySemesterAdjustments,
    parseExamTime,
    parseExamLocation,
    parseKingoExamDocument,
    hasRealSemesterOptions,
    computeSemesterStartMonday,
    extractCalendarFromHomesDocument,
    probeWebViewState,
  };

  root.__GDBTU_PARSER__ = api;
  if (typeof module !== 'undefined' && module.exports) {
    module.exports = api;
  }
})(typeof window !== 'undefined' ? window : globalThis);
