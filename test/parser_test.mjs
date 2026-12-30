import assert from 'node:assert/strict';
import parser from '../assets/config/parser.js';

const range = (from, to) => Array.from({ length: to - from + 1 }, (_, i) => from + i);

// Tiny DOM shim for testing parseKingoReportDocument in Node.js without external packages
function makeNode(tag, attrs, innerHTML, children = []) {
  return {
    tagName: tag.toUpperCase(),
    attrs,
    innerHTML,
    outerHTML: `<${tag}${attrs ? ' ' + attrs : ''}>${innerHTML}</${tag}>`,
    get textContent() {
      return innerHTML.replace(/<[^>]+>/g, '');
    },
    querySelectorAll(selector) {
      const tags = selector
        .split(',')
        .map((s) => s.trim().toLowerCase())
        .filter(Boolean);
      const out = [];
      function walk(node) {
        for (const ch of node.children) {
          if (tags.includes(ch.tagName.toLowerCase())) out.push(ch);
          walk(ch);
        }
      }
      walk({ children });
      return out;
    },
    children,
  };
}

function td(html) {
  const divs = [];
  const divRegex = /<div\b([^>]*)>([\s\S]*?)<\/div>/gi;
  let m;
  while ((m = divRegex.exec(html)) !== null) {
    divs.push(makeNode('div', m[1].trim(), m[2]));
  }
  return makeNode('td', '', html, divs);
}

function tr(cells) {
  return makeNode('tr', '', cells.map((c) => c.outerHTML).join(''), cells);
}

function table(rows) {
  return makeNode('table', '', rows.map((r) => r.outerHTML).join(''), rows);
}

// 1. Test expandWeeks
assert.deepEqual(parser.expandWeeks('1-4,7-9'), [1, 2, 3, 4, 7, 8, 9]);
assert.deepEqual(
  parser.expandWeeks('1-3,6-10,12-16', '双'),
  [2, 6, 8, 10, 12, 14, 16]
);
assert.deepEqual(parser.expandWeeks('1-5', '单'), [1, 3, 5]);
assert.deepEqual(parser.expandWeeks('6'), [6]);

// 1b. Week expressions in the wild: "1-16周", "1~16", "1～16", "1至16", "1—3、5"
assert.deepEqual(parser.expandWeeks('1-16周'), range(1, 16));
assert.deepEqual(parser.expandWeeks('1~8'), range(1, 8));
assert.deepEqual(parser.expandWeeks('1～8'), range(1, 8));
assert.deepEqual(parser.expandWeeks('1至3'), [1, 2, 3]);
assert.deepEqual(parser.expandWeeks('1—3、5'), [1, 2, 3, 5]);
assert.deepEqual(parser.expandWeeks('1-16周', '单'), [1, 3, 5, 7, 9, 11, 13, 15]);

// 1a2. Parity written inside the expression instead of after it
assert.deepEqual(parser.expandWeeks('1-16单周'), [1, 3, 5, 7, 9, 11, 13, 15]);
assert.deepEqual(parser.expandWeeks('1-16(双)'), [2, 4, 6, 8, 10, 12, 14, 16]);
assert.deepEqual(parser.expandWeeks('1-8单,10'), [1, 3, 5, 7, 10]);

// 1c. Course blocks written with a 周 suffix, a tilde range or full-width parity parens
const blockWeekSuffix = parser.parseCourseBlockHtml(
  '<font style="font-weight: bolder">大学物理</font>孙老师 1-16周[1-2]致知楼101',
  2
);
assert.ok(blockWeekSuffix, 'course block with trailing 周 should parse');
assert.deepEqual(blockWeekSuffix.weeks, range(1, 16));
assert.equal(blockWeekSuffix.weeksText, '1-16周');
assert.equal(blockWeekSuffix.startPeriod, 1);
assert.equal(blockWeekSuffix.endPeriod, 2);

const blockTilde = parser.parseCourseBlockHtml(
  '<font style="font-weight: bolder">线性代数</font>周老师 1~8[3-4]明辨楼201',
  3
);
assert.ok(blockTilde, 'course block with ~ range should parse');
assert.deepEqual(blockTilde.weeks, range(1, 8));

const blockFullWidthParity = parser.parseCourseBlockHtml(
  '<font style="font-weight: bolder">体育（羽毛球）</font>吴老师 1-16（单）[5-6]体育馆',
  4
);
assert.ok(blockFullWidthParity, 'course block with full-width parity parens should parse');
assert.equal(blockFullWidthParity.parity, 'odd');
assert.deepEqual(blockFullWidthParity.weeks, [1, 3, 5, 7, 9, 11, 13, 15]);
assert.equal(blockFullWidthParity.location, '体育馆');

// 2. Test computeSemesterStartMonday (same year & cross-year Jan)
assert.equal(
  parser.computeSemesterStartMonday(14, '11-30', '2026-12-06T12:00:00Z'),
  '2026-08-31'
);
assert.equal(
  parser.computeSemesterStartMonday(19, '01-04', '2027-01-06T12:00:00Z'),
  '2026-08-31'
);

// 3. Test real GDBTU Kingo Table 1 (with rowspan="2", 4-period dedup, 双周, multi-course cell) + Table 2
const emptyCell = () => td('<div class="div_nokb" id="k71"></div>');

const gridTable = table([
  // Header row (8 cells: colspan=2 + 7 days)
  tr([
    td(''),
    td('星期一'),
    td('星期二'),
    td('星期三'),
    td('星期四'),
    td('星期五'),
    td('星期六'),
    td('星期日'),
  ]),
  // Row 1 (9 cells: 上午 + 一 + Mon..Sun)
  tr([
    td('<b>上午</b>'),
    td('<b>一</b>'),
    // Mon: two overlapping entries in one cell
    td(
      '<div style="padding-bottom:5px;clear:both;"><font style="font-weight: bolder">前端开发技术（JsJq）</font>张老师 1-4,7-17[1-2]明辨楼302 软件体系架构设计实训室</div>' +
        '<div style="padding-bottom:5px;clear:both;"><font style="font-weight: bolder">前端开发技术（JsJq）</font>张老师 18[1-2]明辨楼302 软件体系架构设计实训室</div>'
    ),
    // Tue: single normal course
    td(
      '<div style="padding-bottom:5px;clear:both;"><font style="font-weight: bolder">马克思主义基本原理</font>李老师 1-4,7-16[1-2]致知楼205</div>'
    ),
    emptyCell(),
    // Thu: 4-period block 6[1-4] (will also be duplicated in Row 2!)
    td(
      '<div style="padding-bottom:5px;clear:both;"><font style="font-weight: bolder">认知实习与社会实践</font>王老师 6[1-4]校外实习基地10</div>'
    ),
    // Fri: even week 双
    td(
      '<div style="padding-bottom:5px;clear:both;"><font style="font-weight: bolder">大学英语（三）</font>赵老师 1-3,6-10,12-16 双 [1-2]信义楼304</div>'
    ),
    emptyCell(),
    emptyCell(),
  ]),
  // Row 2 (8 cells because 上午 has rowspan=2: 二 + Mon..Sun)
  tr([
    td('<b>二</b>'),
    emptyCell(),
    emptyCell(),
    emptyCell(),
    // Thu: duplicated 6[1-4] + two other courses
    td(
      '<div style="padding-bottom:5px;clear:both;"><font style="font-weight: bolder">数据结构与算法分析</font>陈老师 10[3-4]明辨楼404 信息安全实训室</div>' +
        '<div style="padding-bottom:5px;clear:both;"><font style="font-weight: bolder">认知实习与社会实践</font>王老师 6[1-4]校外实习基地10</div>' +
        '<div style="padding-bottom:5px;clear:both;"><font style="font-weight: bolder">高等数学A（一）</font>刘老师 2-4,6,10-18[3-4]信义楼405</div>'
    ),
    emptyCell(),
    emptyCell(),
    emptyCell(),
  ]),
]);

const summaryTable = table([
  tr([
    td('上课班级代码'),
    td('课程'),
    td('总学时'),
    td('学分'),
    td('修读性质'),
    td('任课教师'),
    td('选课状态'),
    td('上课时间地点'),
  ]),
  tr([
    td('0006210-061'),
    td('[0006210]大学美育'),
    td('16'),
    td('1.0'),
    td('初修'),
    td(''),
    td('已选中'),
    td('1-16周'),
  ]),
  tr([
    td('030645-003'),
    td('[030645]前端开发技术（JsJq）'),
    td('64'),
    td('4.0'),
    td('初修'),
    td('[001]张老师'),
    td('已选中'),
    td('1-4,7-17周 一[1-2] 明辨楼302'),
  ]),
]);

const doc = {
  querySelectorAll(sel) {
    if (sel.toLowerCase() === 'table') return [gridTable, summaryTable];
    return [];
  },
};

const result = parser.parseKingoReportDocument(doc);

// Expect exactly 7 unique slotted courses (2 Mon + 1 Tue + 3 Thu [6[1-4] deduped!] + 1 Fri)
assert.equal(result.courses.length, 7, `Expected 7 courses, got ${result.courses.length}`);

// Check Mon course enrichment from Table 2
const monJs = result.courses.find(
  (c) => c.dayOfWeek === 1 && c.weeks.includes(17)
);
assert.ok(monJs);
assert.equal(monJs.name, '前端开发技术（JsJq）');
assert.equal(monJs.teacher, '张老师');
assert.equal(monJs.startPeriod, 1);
assert.equal(monJs.endPeriod, 2);
assert.equal(monJs.location, '明辨楼302 软件体系架构设计实训室');
assert.equal(monJs.courseCode, '030645');
assert.equal(monJs.credits, '4.0');

// Check Fri even-week course
const friEng = result.courses.find((c) => c.dayOfWeek === 5);
assert.ok(friEng);
assert.equal(friEng.parity, 'even');
assert.deepEqual(friEng.weeks, [2, 6, 8, 10, 12, 14, 16]);
assert.equal(friEng.location, '信义楼304');

// Check Thu 4-period dedup
const internships = result.courses.filter((c) => c.name === '认知实习与社会实践');
assert.equal(internships.length, 1);
assert.equal(internships[0].startPeriod, 1);
assert.equal(internships[0].endPeriod, 4);
assert.deepEqual(internships[0].weeks, [6]);

// Check unslotted course in Table 2
assert.equal(result.unslottedCourses.length, 1);
assert.equal(result.unslottedCourses[0].name, '大学美育');
assert.equal(result.unslottedCourses[0].courseCode, '0006210');
assert.equal(result.unslottedCourses[0].timeLocation, '1-16周');

// 4. Test parseExamTime & parseExamLocation
const et1 = parser.parseExamTime('2026-07-07(19周 星期二)08:40-09:40');
assert.deepEqual(et1, {
  rawTime: '2026-07-07(19周 星期二)08:40-09:40',
  date: '2026-07-07',
  weekText: '19周',
  weekdayText: '星期二',
  startTime: '08:40',
  endTime: '09:40',
});

const etFallback = parser.parseExamTime('时间另行通知');
assert.equal(etFallback.date, '');
assert.equal(etFallback.rawTime, '时间另行通知');

const loc1 = parser.parseExamLocation('大旺校区 孵化器楼六幢 孵化器楼6-407');
assert.deepEqual(loc1, {
  location: '大旺校区 孵化器楼六幢 孵化器楼6-407',
  campus: '大旺校区',
  room: '孵化器楼6-407',
});

// Real 2026-2027 term 1 location with space before 阶梯课室 must retain room number
const loc2 = parser.parseExamLocation('星湖校区 明辨楼 明辨楼113 阶梯课室');
assert.deepEqual(loc2, {
  location: '星湖校区 明辨楼 明辨楼113 阶梯课室',
  campus: '星湖校区',
  room: '明辨楼113 阶梯课室',
});

const loc3 = parser.parseExamLocation('星湖校区 明湖田径场 明湖田径场102');
assert.deepEqual(loc3, {
  location: '星湖校区 明湖田径场 明湖田径场102',
  campus: '星湖校区',
  room: '明湖田径场102',
});

// Blank placeholder <option value=""> must NOT be treated as loaded semester options
assert.equal(parser.hasRealSemesterOptions({ options: [{ value: '' }] }), false);
assert.equal(
  parser.hasRealSemesterOptions({ options: [{ value: '' }, { value: '20260' }] }),
  true
);

// 5. Test parseKingoExamDocument with real table structure + dynamic column order + empty state
const examTable = table([
  tr([
    td('课程'),
    td('学分'),
    td('考试时间'),
    td('考试地点'),
    td('座位号'),
  ]),
  tr([
    td('[0325366]Web前端开发技术（HTML5）'),
    td('4.0'),
    td('2026-07-07(19周 星期二)08:40-09:40'),
    td('大旺校区 孵化器楼六幢 孵化器楼6-407'),
    td('22'),
  ]),
  tr([
    td('[0004133]趣味心理与幸福人生'),
    td('2.0'),
    td('2026-06-10(15周 星期三)14:15-15:50'),
    td('大旺校区 教学楼 教学楼4-402'),
    td('36'),
  ]),
]);

const examDoc = {
  body: { textContent: '广东工商职业技术大学考试安排表 考试轮次：2025-2026学年第二学期期末考试' },
  querySelector() { return null; },
  querySelectorAll(sel) {
    if (sel.toLowerCase() === 'table') return [examTable];
    return [];
  },
};

const examParsed = parser.parseKingoExamDocument(examDoc, {
  semesterCode: '20251',
  semesterName: '2025-2026学年第二学期',
  roundCode: '2',
  roundName: '2025-2026学年第二学期期末考试',
});
assert.equal(examParsed.isEmpty, false);
assert.equal(examParsed.exams.length, 2);
assert.equal(examParsed.exams[0].courseCode, '0325366');
assert.equal(examParsed.exams[0].courseName, 'Web前端开发技术（HTML5）');
assert.equal(examParsed.exams[0].credits, '4.0');
assert.equal(examParsed.exams[0].date, '2026-07-07');
assert.equal(examParsed.exams[0].startTime, '08:40');
assert.equal(examParsed.exams[0].endTime, '09:40');
assert.equal(examParsed.exams[0].campus, '大旺校区');
assert.equal(examParsed.exams[0].room, '孵化器楼6-407');
assert.equal(examParsed.exams[0].seatNo, '22');

// Nested wrapper table containing the inner exam table should select the innermost exam table
const wrapperExamTable = table([tr([makeNode('td', '', examTable.outerHTML, [examTable])])]);
const nestedExamDoc = {
  body: { textContent: '广东工商职业技术大学考试安排表' },
  querySelector() { return null; },
  querySelectorAll(sel) {
    if (sel.toLowerCase() === 'table') return [wrapperExamTable, examTable];
    return [];
  },
};
const nestedExamParsed = parser.parseKingoExamDocument(nestedExamDoc, {
  semesterCode: '20260',
  semesterName: '2026-2027学年第一学期',
  roundCode: '2',
  roundName: '2026-2027学年第一学期期末考试',
});
assert.equal(nestedExamParsed.exams.length, 2);

// Swapped column order should still map dynamically
const swappedExamTable = table([
  tr([
    td('座位号'),
    td('考试地点'),
    td('考试时间'),
    td('课程'),
  ]),
  tr([
    td('62'),
    td('大旺校区 孵化器楼六幢 孵化器楼6-404'),
    td('2026-03-22(3周 星期日)10:00-11:40'),
    td('[1321005]高等数学A（一）'),
  ]),
]);
const swappedDoc = {
  body: { textContent: '' },
  querySelector() { return null; },
  querySelectorAll(sel) {
    if (sel.toLowerCase() === 'table') return [swappedExamTable];
    return [];
  },
};
const swappedParsed = parser.parseKingoExamDocument(swappedDoc, {
  semesterCode: '20251',
  semesterName: '2025-2026学年第二学期',
  roundCode: '1',
  roundName: '2025-2026学年第二学期期初补考',
});
assert.equal(swappedParsed.exams.length, 1);
assert.equal(swappedParsed.exams[0].courseName, '高等数学A（一）');
assert.equal(swappedParsed.exams[0].seatNo, '62');
assert.equal(swappedParsed.exams[0].date, '2026-03-22');

// Empty state ("没有检索到记录!")
const emptyExamDoc = {
  body: { textContent: '没有检索到记录!' },
  querySelector() { return null; },
  querySelectorAll() { return []; },
};
const emptyExamParsed = parser.parseKingoExamDocument(emptyExamDoc, {
  semesterCode: '20260',
  semesterName: '2026-2027学年第一学期',
  roundCode: '1',
  roundName: '2026-2027学年第一学期期初补考',
});
assert.equal(emptyExamParsed.isEmpty, true);
assert.deepEqual(emptyExamParsed.exams, []);

// 5. Semester adjustment hotfix: 2026-2027学年第一学期 Week 19 Mon–Wed follows Week 5 Mon–Wed
const sampleAdjCourses = [
  { name: '大学英语（三）', teacher: '刘凤侠', dayOfWeek: 1, startPeriod: 5, endPeriod: 6, weeks: [1, 2, 3, 4, 5, 7], weeksText: '1-5,7周', location: '信义楼304' },
  { name: '前端开发技术', teacher: '郭源', dayOfWeek: 1, startPeriod: 1, endPeriod: 2, weeks: [1, 2, 3, 4, 7, 18], weeksText: '1-4,7,18周', location: '明辨楼302' },
  { name: '数据库原理', teacher: '崔迪', dayOfWeek: 2, startPeriod: 5, endPeriod: 6, weeks: [1, 5, 17], weeksText: '1,5,17周', location: '明辨楼210' },
  { name: '中华优秀传统文化', teacher: '李广宽', dayOfWeek: 3, startPeriod: 1, endPeriod: 2, weeks: [1, 5, 16], weeksText: '1,5,16周', location: '博学楼113' },
  { name: '周四课程', teacher: '张老师', dayOfWeek: 4, startPeriod: 3, endPeriod: 4, weeks: [1, 5, 16], weeksText: '1,5,16周', location: '致知楼101' },
  { name: '原生已含19周', teacher: '王老师', dayOfWeek: 2, startPeriod: 1, endPeriod: 2, weeks: [5, 19], weeksText: '5,19周', location: '致知楼102' },
];
const adjusted2026 = parser.applySemesterAdjustments(sampleAdjCourses, '2026-2027学年第一学期', null);
assert.equal(adjusted2026.length, sampleAdjCourses.length + 3);
const clonedW19 = adjusted2026.filter((c) => c.weeksText === '19周（第5周调课）');
assert.deepEqual(
  clonedW19.map((c) => `${c.name}@d${c.dayOfWeek}`),
  ['大学英语（三）@d1', '数据库原理@d2', '中华优秀传统文化@d3']
);
assert.ok(clonedW19.every((c) => c.weeks.length === 1 && c.weeks[0] === 19));
// Original courses keep their exact weeks intact
assert.deepEqual(adjusted2026[0].weeks, [1, 2, 3, 4, 5, 7]);
// Other semesters are unaffected
const otherSem = parser.applySemesterAdjustments(sampleAdjCourses, '2026-2027学年第二学期', { startMonday: '2027-03-01' });
assert.equal(otherSem.length, sampleAdjCourses.length);

console.log(
  'ALL PARSER TESTS PASSED! Parsed courses:',
  result.courses.length,
  'Unslotted:',
  result.unslottedCourses.length,
  'Exams:',
  examParsed.exams.length + swappedParsed.exams.length
);
