RESEARCH TERMINAL V19 — V18 업로드본 기반
1. 기존 config.js는 유지하고 ZIP의 HTML/JS/CSS 파일을 교체하세요.
2. Supabase SQL Editor에서 name-lock.sql을 실행하면 이름 변경 서버 차단이 적용됩니다.
3. 관리자 DASHBOARD 또는 SETTINGS > EROSION CONTROL에서 0~100 정수 입력 후 저장.
4. 연구원 화면은 정상 접속 중 약 5초 간격으로 갱신합니다. 모달이 열려 있거나 탭이 숨겨진 경우 갱신이 지연됩니다.
5. 침식률은 기존 10/30/60/90% 단계 유지, 동화율은 20/40/60/80/100% 단계 추가.
6. 관리자 이름 변경 UI는 원본에 없으며 로그인 이름과의 연동을 확인할 수 없어 추가하지 않았습니다. SQL은 관리자 변경을 허용합니다.
7. JS 문법 검사 완료. 실제 Supabase 연결 및 SQL 실행 테스트는 미실시.

V20: strengthened erosion palette, map background, panel borders, and independent assimilation scanlines. CSS only; no new SQL.

V22: run location-badges.sql BEFORE replacing JS/CSS. Map badges on both pages. Existing config.js unchanged.
V23: import confirmation always visible; validation status shown inline.

V24: ITEMS / STORE selection and bulk deletion controls. Existing database constraints apply.
