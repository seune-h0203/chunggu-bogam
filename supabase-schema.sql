-- ============================================
-- 청구보감 MVP 1주차 — Supabase DB Schema
-- ============================================
-- Supabase SQL Editor에서 이 파일을 실행하세요.
-- https://supabase.com/dashboard → 프로젝트 → SQL Editor

-- 1. 수가 기준 테이블 (다빈도 20개로 시작)
CREATE TABLE IF NOT EXISTS fee_standards (
  id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  code       TEXT NOT NULL UNIQUE,
  name       TEXT NOT NULL,
  category   TEXT NOT NULL,
  price      INTEGER NOT NULL,
  daily_limit INTEGER,          -- 일일 허용 횟수 (NULL = 제한 없음)
  weekly_limit INTEGER,         -- 주간 허용 횟수
  is_ssi     BOOLEAN DEFAULT FALSE, -- 선별집중심사 대상 여부
  note       TEXT DEFAULT '',
  source     TEXT DEFAULT '시연용 데이터',
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- 2. 조정사유 코드 테이블
CREATE TABLE IF NOT EXISTS adj_codes (
  id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  code       TEXT NOT NULL UNIQUE,
  category   TEXT NOT NULL,     -- A, F, K, B, J, M, D, T, N, C
  message    TEXT NOT NULL,
  fix_guide  TEXT NOT NULL,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- 3. 점검 결과 테이블
CREATE TABLE IF NOT EXISTS check_results (
  id           BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id      UUID REFERENCES auth.users(id) ON DELETE CASCADE,
  diagnosis    TEXT,
  accident_date DATE,
  claim_date   DATE,
  is_admitted  BOOLEAN DEFAULT FALSE,
  items        JSONB NOT NULL,   -- [{code, times, price}, ...]
  issues       JSONB NOT NULL,   -- [{id, risk, title, body, fix}, ...]
  issue_count  INTEGER DEFAULT 0,
  created_at   TIMESTAMPTZ DEFAULT NOW()
);

-- 4. 학습 규칙 테이블
CREATE TABLE IF NOT EXISTS learned_rules (
  id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id    UUID REFERENCES auth.users(id) ON DELETE CASCADE,
  adj_code   TEXT NOT NULL,
  fee_codes  TEXT[] NOT NULL,    -- 관련 수가 코드 배열
  fix_guide  TEXT,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- 5. RLS (Row Level Security) 활성화
ALTER TABLE fee_standards ENABLE ROW LEVEL SECURITY;
ALTER TABLE adj_codes ENABLE ROW LEVEL SECURITY;
ALTER TABLE check_results ENABLE ROW LEVEL SECURITY;
ALTER TABLE learned_rules ENABLE ROW LEVEL SECURITY;

-- fee_standards, adj_codes: 모든 인증 사용자가 읽기 가능
CREATE POLICY "fee_standards_read" ON fee_standards FOR SELECT TO authenticated USING (true);
CREATE POLICY "adj_codes_read" ON adj_codes FOR SELECT TO authenticated USING (true);

-- check_results: 본인 데이터만 CRUD
CREATE POLICY "check_results_own" ON check_results FOR ALL TO authenticated
  USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);

-- learned_rules: 본인 데이터만 CRUD
CREATE POLICY "learned_rules_own" ON learned_rules FOR ALL TO authenticated
  USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);

-- 비인증 사용자도 fee_standards 읽기 가능 (시연 모드)
CREATE POLICY "fee_standards_anon" ON fee_standards FOR SELECT TO anon USING (true);
CREATE POLICY "adj_codes_anon" ON adj_codes FOR SELECT TO anon USING (true);

-- ============================================
-- 초기 데이터: 다빈도 수가 20개
-- ============================================
INSERT INTO fee_standards (code, name, category, price, daily_limit, weekly_limit, is_ssi, note) VALUES
('AA257', '재진 진찰료(의원)',   '진찰', 8640,  NULL, NULL, FALSE, ''),
('40001', '체침(자입+유침)',     '침',   4400,  1,    NULL, FALSE, '일 1회'),
('40003', '전침',               '침',   5050,  1,    NULL, FALSE, '일 1회'),
('40011', '부항(건식)',          '부항', 2600,  1,    NULL, FALSE, '일 1회'),
('40012', '부항(습식)',          '부항', 3900,  1,    NULL, FALSE, '일 1회'),
('40020', '뜸(직접구술)',        '뜸',   3080,  1,    NULL, FALSE, '일 1회'),
('40021', '뜸(간접구술)',        '뜸',   3080,  1,    NULL, FALSE, '일 1회'),
('40030', '추나(단순)',          '추나', 26600, 1,    NULL, TRUE,  '선별집중심사'),
('40031', '추나(복잡)',          '추나', 53300, 1,    NULL, TRUE,  '선별집중심사'),
('40040', '약침(일반)',          '약침', 20000, NULL, 3,    TRUE,  '선별집중심사 주3회'),
('40041', '약침(봉약침)',        '약침', 23100, NULL, 3,    TRUE,  '선별집중심사 주3회'),
('40050', '첩약(일반)',          '첩약', 38500, NULL, NULL, TRUE,  '선별집중심사 7일분'),
('40051', '첩약(가감방)',        '첩약', 46200, NULL, NULL, TRUE,  '선별집중심사'),
('40060', '도인운동요법',        '처치', 5050,  1,    NULL, TRUE,  '선별집중심사'),
('40061', '한방정신요법',        '처치', 10700, 1,    NULL, FALSE, '일 1회'),
('40070', 'ICT(간섭파)',         '물리치료', 4600, 1, NULL, FALSE, '일 1회'),
('40071', 'TENS(경피신경자극)',   '물리치료', 3600, 1, NULL, FALSE, '일 1회'),
('40072', '초음파치료',          '물리치료', 3080, NULL, NULL, FALSE, ''),
('40073', '적외선치료',          '물리치료', 1540, NULL, NULL, FALSE, ''),
('40090', 'X-ray(단순)',         '검사', 11000, NULL, NULL, FALSE, '')
ON CONFLICT (code) DO NOTHING;

-- 초기 데이터: 주요 조정사유 코드 (A코드 중심, 1주차)
INSERT INTO adj_codes (code, category, message, fix_guide) VALUES
('A1001', 'A', '고시 단가 초과 청구', '고시 단가에 맞게 금액을 재산정하세요.'),
('A1002', 'A', '약제비 산정기준 초과', '약제비 급여목록 단가를 확인하세요.'),
('A1003', 'A', '재료대 산정기준 초과', '치료재료 상한가를 확인하세요.'),
('A2001', 'A', '본인부담금 산정 오류', '본인부담률을 재확인하세요.'),
('F1001', 'F', '일일 허용 횟수 초과', '해당 행위의 일일 산정 횟수를 확인하세요.'),
('K1001', 'K', '비급여 대상 청구', '비급여 항목 여부를 재확인하세요.'),
('B1001', 'B', '중복 산정', '동일 항목 중복 청구 여부를 확인하세요.')
ON CONFLICT (code) DO NOTHING;
