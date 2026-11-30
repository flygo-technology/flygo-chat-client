import { expect, test } from "bun:test";
import { isOwnStoreWrite, logEntry, pageTemplate, pinnedBlock, pinnedOf, safeName } from "./project-memory";

const st = { page: "P1", folder: "/AI/Dự án X", pageTitle: "AI · Dự án X" };
test("pinnedOf: phần ghim + 5 mục nhật ký cuối", () => {
  let md = pageTemplate({ id: "p", name: "Dự án X" }, st.folder);
  for (let i = 1; i <= 7; i++) md += `\n### mục ${i}\n\nrecap ${i}\n`;
  const { pin, log } = pinnedOf(md);
  expect(pin).toContain("Mục tiêu");
  expect(pin).not.toContain("Nhật ký");
  expect(log).toContain("mục 7");
  expect(log).toContain("mục 3");
  expect(log).not.toContain("mục 2\n");
  expect(pinnedBlock({ id: "p", name: "Dự án X" }, st, md)).toContain("id trang P1");
});
test("isOwnStoreWrite: chỉ đúng trang / thư mục của dự án", () => {
  expect(isOwnStoreWrite("mcp__flygo_chat__vn_flygo_wiki__update_page", { page: "P1" }, st)).toBe(true);
  expect(isOwnStoreWrite("vn_flygo_wiki__update_page", { page: "P2" }, st)).toBe(false);
  expect(isOwnStoreWrite("vn_flygo_web_drive__drive_write_file", { path: "/AI/Dự án X/a.md" }, st)).toBe(true);
  expect(isOwnStoreWrite("vn_flygo_web_drive__drive_write_file", { path: "/AI/Dự án X/../b" }, st)).toBe(false);
  expect(isOwnStoreWrite("vn_flygo_web_drive__drive_write_file", { path: "/AI/Dự án Xy/a" }, st)).toBe(false);
  expect(isOwnStoreWrite("vn_flygo_wiki__delete_page", { page: "P1" }, st)).toBe(false);
  expect(isOwnStoreWrite("vn_flygo_wiki__update_page", { page: "P1" }, null)).toBe(false);
});
test("safeName / logEntry", () => {
  expect(safeName("a/b:c")).toBe("a b c");
  expect(logEntry({ at: 0, session: "S", bot: "b", recap: "xong", links: [{ title: "r", url: "u" }] })).toContain("- 📎 [r](u)");
});
