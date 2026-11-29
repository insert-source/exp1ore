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

V29: execute v29.sql; replace admin.js and admin.css. Reorder only with all DAY and empty search.

V30: V29 적용 후 v30.sql 실행, admin.js 교체 (통합 ZIP 포함). 기존 범위는 assigned_days가 NULL일 때 그대로 적용. DAY 배치에서 교체/추가/제거 가능. 공통은 7일 전체, 미배치는 빈 배열. 자동 일정 OFF에서는 기존처럼 일차 제한 미적용. 장소 체크는 장소만 선택, 하위 적용 체크로 일괄 배치. DAY 전용 삭제/덮어쓰기는 해당 일차에만 배치된 결과만 삭제하며 다중 일차 결과는 보존. 기존 개방/폐쇄 입력은 미배치 배열이 아닌 기존 범위 방식용이며 명시 배치 이후에는 DAY 배치로 수정. 장소 정렬은 지도 좌표와 무관. SQL 및 브라우저 실환경 미검증.

V37: 기존 V36 적용 상태에서 v37.sql만 실행한 뒤 HTML/JS/CSS 교체. config.js 유지. 자동 일정 OFF에서도 수동 DAY 적용, 미지정 시 DAY 1. 자동 일정 ON은 예약 시작일 기준(수동 지정 우선). 개방 일차부터 누적, 기존 폐쇄 일차는 해당 일차 시작부터 숨김, 명시 assigned_days는 기존 지정 일차만 공개. 탐사 시간 제한은 기존대로. 관리자 목록은 변경 없음. 현재 위치 예외 및 기존 장소 표시/해금 조건 유지. 실제 DB 실행 미검증. SQL 마지막 조회로 장소 일차 확인.

V38: V37 적용 후 v38.sql 실행. DAY SCHEDULE에서 DAY 1 시작일(KST)을 설정하면 7일 일정을 매일 자정 기준으로 덮어쓰고 수동 DAY를 해제합니다. 테스트 DAY 적용은 예약 시간만 무시하며 탐사 수동 차단은 유지합니다. 자동 일차 복귀로 테스트 종료. 시작일 재설정은 플레이어/조사/보상 기록을 초기화하지 않습니다. 시작 전 DAY 1 공개는 V37 규칙 유지, 자동 탐사는 시작 전 차단. 휴식일 탐사 허용 여부는 기존 탐사 수동 차단으로 관리. 실제 DB 실행 미검증.

V40: 연구원 ENDING 탭 제거. 공개 엔딩은 접속마다 독립 팝업으로 표시. V39 SQL 적용 상태라면 추가 SQL 불필요. config.js 유지.

V41: cinematic ending popup, branch-specific neon, centered typography. No new SQL. Keep config.js.
