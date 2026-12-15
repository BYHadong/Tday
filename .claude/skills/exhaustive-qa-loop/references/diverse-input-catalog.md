# Diverse Input Catalog for Exhaustive QA

Use these input categories on every screen with text fields, tables, search, import, or export:

1. **Multilingual & Emoji**:
   - Korean + English + Japanese + Emoji: `"성수동 카페 ☕ Lunch & ランチ 🍱"`
2. **Long Strings (Overflow & Ellipsis Check)**:
   - 80–120+ character merchant names, activity titles, and notes without spaces or with mixed spaces.
3. **Special Characters & Escaping (CSV / Markdown / HTML)**:
   - `"가맹점, \"특수\" | <태그> & 테스트 ☕\n둘째줄"`
   - Verify RFC-4180 CSV quoting, Markdown `|` pipe escaping, and HTML `< > & "` escaping in exports.
4. **Numeric, Date & Midnight Boundaries**:
   - `0`, negative numbers, `int` max/large KRW amounts (`999999999`).
   - Billing day `31` on 30-day months and February.
   - Midnight-crossing activity blocks (e.g., `23:30 ~ 06:30` next day) verified on both start day and next day.
5. **Invalid & Adversarial Inputs**:
   - Invalid IPs (`"8.8.8.8"`, `"192.168.0.12:99999"`, `"not-an-ip"`), empty submissions, duplicate imports.
6. **Real Dataset & Persistence**:
   - Import real CSV/XLSX datasets, re-import to verify duplicate detection, and cold-restart the app to verify encrypted storage persistence.
