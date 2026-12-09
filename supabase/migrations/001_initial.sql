-- ============================================================
-- 청구보감 (ChungguBogam) — 전체 데이터베이스 스키마
-- Supabase PostgreSQL
-- ============================================================

-- Enable UUID extension
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- ────────────────────────────────────────────────────────────
-- 1. 한방 수가 기준 (Fee Standards)
-- ────────────────────────────────────────────────────────────
CREATE TABLE fee_standards (
  id SERIAL PRIMARY KEY,
  code TEXT UNIQUE NOT NULL,
  name TEXT NOT NULL,
  category TEXT NOT NULL,
  price INTEGER NOT NULL,
  daily_limit INTEGER,
  weekly_limit INTEGER,
  is_ssi BOOLEAN DEFAULT FALSE,
  effective_date DATE DEFAULT '2026-01-01',
  source_notice TEXT,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX idx_fee_standards_code ON fee_standards(code);
CREATE INDEX idx_fee_standards_category ON fee_standards(category);

-- ────────────────────────────────────────────────────────────
-- 2. 조정사유 코드 (Adjustment Reason Codes)
-- ────────────────────────────────────────────────────────────
CREATE TABLE adj_codes (
  id SERIAL PRIMARY KEY,
  code TEXT UNIQUE NOT NULL,
  category TEXT NOT NULL,
  message TEXT NOT NULL,
  fix_guide TEXT NOT NULL,
  severity TEXT DEFAULT 'medium' CHECK (severity IN ('low','medium','high','critical')),
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX idx_adj_codes_code ON adj_codes(code);
CREATE INDEX idx_adj_codes_category ON adj_codes(category);

-- ────────────────────────────────────────────────────────────
-- 3. 조합 규칙 (Combination Rules) — DB 기반
-- ────────────────────────────────────────────────────────────
CREATE TABLE combo_rules (
  id SERIAL PRIMARY KEY,
  rule_id TEXT UNIQUE NOT NULL,
  label TEXT NOT NULL,
  description TEXT,
  match_conditions JSONB NOT NULL,
  body_template TEXT NOT NULL,
  fix_guide TEXT NOT NULL,
  checklist TEXT[] NOT NULL DEFAULT '{}',
  risk_level TEXT DEFAULT 'med' CHECK (risk_level IN ('high','med','low','info')),
  is_active BOOLEAN DEFAULT TRUE,
  sort_order INTEGER DEFAULT 0,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX idx_combo_rules_active ON combo_rules(is_active) WHERE is_active = TRUE;

-- ────────────────────────────────────────────────────────────
-- 4. 상병-진료법 매칭 (Diagnosis → Treatment Mapping)
-- ────────────────────────────────────────────────────────────
CREATE TABLE diagnosis_treatment_map (
  id SERIAL PRIMARY KEY,
  diagnosis_code TEXT NOT NULL,
  diagnosis_name TEXT NOT NULL,
  body_region TEXT,
  recommended_treatments JSONB NOT NULL DEFAULT '[]',
  contraindicated_treatments JSONB DEFAULT '[]',
  typical_duration_weeks INTEGER,
  typical_frequency TEXT,
  insurance_notes TEXT,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX idx_dtm_diagnosis ON diagnosis_treatment_map(diagnosis_code);
CREATE INDEX idx_dtm_region ON diagnosis_treatment_map(body_region);

-- ────────────────────────────────────────────────────────────
-- 5. 진료법-약처방 매칭 (Treatment → Prescription Mapping)
-- ────────────────────────────────────────────────────────────
CREATE TABLE treatment_prescription_map (
  id SERIAL PRIMARY KEY,
  treatment_category TEXT NOT NULL,
  treatment_codes TEXT[] NOT NULL DEFAULT '{}',
  diagnosis_codes TEXT[] DEFAULT '{}',
  recommended_prescriptions JSONB NOT NULL DEFAULT '[]',
  notes TEXT,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX idx_tpm_category ON treatment_prescription_map(treatment_category);

-- ────────────────────────────────────────────────────────────
-- 6. 사용자 점검 결과 (User Check Results)
-- ────────────────────────────────────────────────────────────
CREATE TABLE check_results (
  id UUID DEFAULT uuid_generate_v4() PRIMARY KEY,
  user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
  diagnosis TEXT,
  diagnosis_name TEXT,
  accident_date DATE,
  claim_date DATE,
  is_admitted BOOLEAN DEFAULT FALSE,
  items JSONB NOT NULL DEFAULT '[]',
  issues JSONB NOT NULL DEFAULT '[]',
  issue_count INTEGER DEFAULT 0,
  matched_treatments JSONB,
  total_amount INTEGER DEFAULT 0,
  risk_score NUMERIC(3,1) DEFAULT 0,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX idx_check_results_user ON check_results(user_id);
CREATE INDEX idx_check_results_date ON check_results(created_at DESC);

-- ────────────────────────────────────────────────────────────
-- 7. 학습된 삭감 패턴 (Learned Reduction Rules)
-- ────────────────────────────────────────────────────────────
CREATE TABLE learned_rules (
  id UUID DEFAULT uuid_generate_v4() PRIMARY KEY,
  user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
  adj_code TEXT NOT NULL,
  fee_codes TEXT[] NOT NULL DEFAULT '{}',
  fix_guide TEXT,
  occurrence_count INTEGER DEFAULT 1,
  last_seen TIMESTAMPTZ DEFAULT NOW(),
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX idx_learned_rules_user ON learned_rules(user_id);

-- ────────────────────────────────────────────────────────────
-- 8. 생성 문서 이력 (Generated Documents)
-- ────────────────────────────────────────────────────────────
CREATE TABLE generated_documents (
  id UUID DEFAULT uuid_generate_v4() PRIMARY KEY,
  user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
  template_type TEXT NOT NULL CHECK (template_type IN ('week8','multi','chuna')),
  diagnosis TEXT,
  input_data JSONB NOT NULL DEFAULT '{}',
  output_text TEXT NOT NULL,
  check_result_id UUID REFERENCES check_results(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX idx_generated_docs_user ON generated_documents(user_id);

-- ────────────────────────────────────────────────────────────
-- 9. Row Level Security (RLS)
-- ────────────────────────────────────────────────────────────

-- 공개 참조 테이블: 누구나 읽기 가능
ALTER TABLE fee_standards ENABLE ROW LEVEL SECURITY;
CREATE POLICY "fee_standards_read" ON fee_standards FOR SELECT USING (true);

ALTER TABLE adj_codes ENABLE ROW LEVEL SECURITY;
CREATE POLICY "adj_codes_read" ON adj_codes FOR SELECT USING (true);

ALTER TABLE combo_rules ENABLE ROW LEVEL SECURITY;
CREATE POLICY "combo_rules_read" ON combo_rules FOR SELECT USING (true);

ALTER TABLE diagnosis_treatment_map ENABLE ROW LEVEL SECURITY;
CREATE POLICY "dtm_read" ON diagnosis_treatment_map FOR SELECT USING (true);

ALTER TABLE treatment_prescription_map ENABLE ROW LEVEL SECURITY;
CREATE POLICY "tpm_read" ON treatment_prescription_map FOR SELECT USING (true);

-- 사용자 데이터: 본인만 CRUD
ALTER TABLE check_results ENABLE ROW LEVEL SECURITY;
CREATE POLICY "check_results_own" ON check_results
  FOR ALL USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

ALTER TABLE learned_rules ENABLE ROW LEVEL SECURITY;
CREATE POLICY "learned_rules_own" ON learned_rules
  FOR ALL USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

ALTER TABLE generated_documents ENABLE ROW LEVEL SECURITY;
CREATE POLICY "generated_docs_own" ON generated_documents
  FOR ALL USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

-- ────────────────────────────────────────────────────────────
-- 10. updated_at 자동 갱신 트리거
-- ────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION update_updated_at()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_fee_standards_updated
  BEFORE UPDATE ON fee_standards
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

CREATE TRIGGER trg_combo_rules_updated
  BEFORE UPDATE ON combo_rules
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

-- ────────────────────────────────────────────────────────────
-- 11. 한의원/조직 (Clinics / Organizations)
-- ────────────────────────────────────────────────────────────
CREATE TABLE clinics (
  id UUID DEFAULT uuid_generate_v4() PRIMARY KEY,
  name TEXT NOT NULL,
  business_number TEXT,
  owner_user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  plan TEXT DEFAULT 'free' CHECK (plan IN ('free','basic','pro','enterprise')),
  settings JSONB DEFAULT '{}',
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX idx_clinics_owner ON clinics(owner_user_id);

CREATE TRIGGER trg_clinics_updated
  BEFORE UPDATE ON clinics
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

-- ────────────────────────────────────────────────────────────
-- 12. 한의원 멤버 (Clinic Members)
-- ────────────────────────────────────────────────────────────
CREATE TABLE clinic_members (
  id UUID DEFAULT uuid_generate_v4() PRIMARY KEY,
  clinic_id UUID REFERENCES clinics(id) ON DELETE CASCADE NOT NULL,
  user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
  role TEXT DEFAULT 'member' CHECK (role IN ('owner','admin','member','viewer')),
  invited_at TIMESTAMPTZ DEFAULT NOW(),
  joined_at TIMESTAMPTZ,
  is_active BOOLEAN DEFAULT TRUE,
  UNIQUE(clinic_id, user_id)
);

CREATE INDEX idx_clinic_members_clinic ON clinic_members(clinic_id);
CREATE INDEX idx_clinic_members_user ON clinic_members(user_id);

-- ────────────────────────────────────────────────────────────
-- 13. 환자 레코드 (Patient Records — 차트번호 기반, PII 미포함)
-- ────────────────────────────────────────────────────────────
CREATE TABLE patients (
  id UUID DEFAULT uuid_generate_v4() PRIMARY KEY,
  clinic_id UUID REFERENCES clinics(id) ON DELETE CASCADE NOT NULL,
  chart_number TEXT NOT NULL,
  accident_date DATE,
  insurer TEXT,
  body_parts TEXT[] DEFAULT '{}',
  status TEXT DEFAULT 'active' CHECK (status IN ('active','discharged','suspended')),
  first_visit DATE,
  total_visits INTEGER DEFAULT 0,
  notes TEXT,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE(clinic_id, chart_number)
);

CREATE INDEX idx_patients_clinic ON patients(clinic_id);
CREATE INDEX idx_patients_chart ON patients(chart_number);
CREATE INDEX idx_patients_status ON patients(status) WHERE status = 'active';

CREATE TRIGGER trg_patients_updated
  BEFORE UPDATE ON patients
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

-- ────────────────────────────────────────────────────────────
-- 14. 보험사별 심사 기준 (Insurer-Specific Rules)
-- ────────────────────────────────────────────────────────────
CREATE TABLE insurer_rules (
  id SERIAL PRIMARY KEY,
  insurer_id TEXT NOT NULL,
  insurer_name TEXT NOT NULL,
  strict_categories TEXT[] DEFAULT '{}',
  daily_multiplier NUMERIC(3,2) DEFAULT 1.00,
  notes TEXT,
  rule_details JSONB DEFAULT '{}',
  effective_date DATE DEFAULT '2026-01-01',
  is_active BOOLEAN DEFAULT TRUE,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE UNIQUE INDEX idx_insurer_rules_id ON insurer_rules(insurer_id) WHERE is_active = TRUE;

CREATE TRIGGER trg_insurer_rules_updated
  BEFORE UPDATE ON insurer_rules
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

-- ────────────────────────────────────────────────────────────
-- 15. check_results에 clinic_id, insurer, body_parts 컬럼 추가
-- ────────────────────────────────────────────────────────────
ALTER TABLE check_results ADD COLUMN IF NOT EXISTS clinic_id UUID REFERENCES clinics(id) ON DELETE SET NULL;
ALTER TABLE check_results ADD COLUMN IF NOT EXISTS insurer TEXT;
ALTER TABLE check_results ADD COLUMN IF NOT EXISTS body_parts TEXT[] DEFAULT '{}';
ALTER TABLE check_results ADD COLUMN IF NOT EXISTS patient_chart TEXT;

CREATE INDEX idx_check_results_clinic ON check_results(clinic_id);
CREATE INDEX idx_check_results_insurer ON check_results(insurer);

-- ────────────────────────────────────────────────────────────
-- 16. 다사용자 RLS 정책
-- ────────────────────────────────────────────────────────────

-- clinics: 소속 멤버만 조회, owner/admin만 수정
ALTER TABLE clinics ENABLE ROW LEVEL SECURITY;
CREATE POLICY "clinics_read" ON clinics FOR SELECT USING (
  owner_user_id = auth.uid() OR
  id IN (SELECT clinic_id FROM clinic_members WHERE user_id = auth.uid() AND is_active = TRUE)
);
CREATE POLICY "clinics_write" ON clinics FOR INSERT WITH CHECK (owner_user_id = auth.uid());
CREATE POLICY "clinics_update" ON clinics FOR UPDATE USING (
  owner_user_id = auth.uid() OR
  id IN (SELECT clinic_id FROM clinic_members WHERE user_id = auth.uid() AND role IN ('owner','admin') AND is_active = TRUE)
);

-- clinic_members: 같은 한의원 멤버만 조회, owner/admin만 관리
ALTER TABLE clinic_members ENABLE ROW LEVEL SECURITY;
CREATE POLICY "clinic_members_read" ON clinic_members FOR SELECT USING (
  clinic_id IN (SELECT clinic_id FROM clinic_members cm WHERE cm.user_id = auth.uid() AND cm.is_active = TRUE)
);
CREATE POLICY "clinic_members_manage" ON clinic_members FOR ALL USING (
  clinic_id IN (SELECT clinic_id FROM clinic_members cm WHERE cm.user_id = auth.uid() AND cm.role IN ('owner','admin') AND cm.is_active = TRUE)
);

-- patients: 소속 한의원 멤버만 CRUD
ALTER TABLE patients ENABLE ROW LEVEL SECURITY;
CREATE POLICY "patients_clinic_access" ON patients FOR ALL USING (
  clinic_id IN (SELECT clinic_id FROM clinic_members WHERE user_id = auth.uid() AND is_active = TRUE)
) WITH CHECK (
  clinic_id IN (SELECT clinic_id FROM clinic_members WHERE user_id = auth.uid() AND is_active = TRUE)
);

-- insurer_rules: 누구나 읽기 가능 (참조 테이블)
ALTER TABLE insurer_rules ENABLE ROW LEVEL SECURITY;
CREATE POLICY "insurer_rules_read" ON insurer_rules FOR SELECT USING (true);

-- check_results: 기존 정책 유지 + clinic 멤버도 조회 가능
CREATE POLICY "check_results_clinic_read" ON check_results FOR SELECT USING (
  clinic_id IS NOT NULL AND clinic_id IN (
    SELECT clinic_id FROM clinic_members WHERE user_id = auth.uid() AND is_active = TRUE
  )
);

-- ────────────────────────────────────────────────────────────
-- 11. 서버사이드 청구 점검 함수 (PostgreSQL Function)
-- ────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION check_claim(
  p_items JSONB,
  p_diagnosis TEXT DEFAULT NULL,
  p_accident_date DATE DEFAULT NULL,
  p_claim_date DATE DEFAULT NULL,
  p_is_admitted BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_issues JSONB := '[]'::JSONB;
  v_item JSONB;
  v_fee RECORD;
  v_rule RECORD;
  v_days INTEGER := 0;
  v_cat_set TEXT[] := '{}';
  v_cat_count INTEGER := 0;
  v_has_chuna BOOLEAN := FALSE;
  v_has_yakcim BOOLEAN := FALSE;
  v_has_cheop BOOLEAN := FALSE;
  v_has_doin BOOLEAN := FALSE;
  v_has_complex_chuna BOOLEAN := FALSE;
  v_chuna_count INTEGER := 0;
  v_yakcim_count INTEGER := 0;
  v_complex_chuna_count INTEGER := 0;
  v_cheop_days INTEGER := 0;
  v_physio_count INTEGER := 0;
  v_exam_count INTEGER := 0;
  v_item_code TEXT;
  v_item_times INTEGER;
  v_item_price INTEGER;
  v_weeks INTEGER;
  v_ctx JSONB;
BEGIN
  -- 기간 계산
  IF p_accident_date IS NOT NULL AND p_claim_date IS NOT NULL THEN
    v_days := p_claim_date - p_accident_date;
  END IF;

  -- 항목 분석
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
  LOOP
    v_item_code := v_item->>'code';
    v_item_times := COALESCE((v_item->>'times')::INTEGER, 1);
    v_item_price := COALESCE((v_item->>'price')::INTEGER, 0);

    SELECT * INTO v_fee FROM fee_standards WHERE code = v_item_code;

    IF v_fee IS NOT NULL THEN
      -- 카테고리 수집
      IF NOT v_fee.category = ANY(v_cat_set) THEN
        v_cat_set := array_append(v_cat_set, v_fee.category);
      END IF;

      -- 단가 확인
      IF v_item_price > 0 AND v_fee.price > 0 AND v_item_price > v_fee.price * 1.05 THEN
        v_issues := v_issues || jsonb_build_object(
          'id', 'A-01', 'risk', 'high',
          'title', '단가 차이 확인 필요',
          'body', format('%s(%s): 입력 %s원 → 기준 %s원', v_fee.name, v_item_code, v_item_price, v_fee.price),
          'fix', '최신 고시 단가를 확인하여 금액을 재산정하세요.'
        );
      END IF;

      -- 일일 한도
      IF v_fee.daily_limit IS NOT NULL AND v_item_times > v_fee.daily_limit * 31 THEN
        v_issues := v_issues || jsonb_build_object(
          'id', 'B-01', 'risk', 'med',
          'title', '일일 한도 초과 가능성',
          'body', format('%s(%s): %s회 — 일 %s회 기준 대비 초과 가능성', v_fee.name, v_item_code, v_item_times, v_fee.daily_limit),
          'fix', '청구 기간 대비 일일 허용 횟수를 확인하세요.'
        );
      END IF;

      -- 플래그 설정
      IF v_item_code IN ('40030','40031','40032','40033','40034') THEN
        v_has_chuna := TRUE;
        v_chuna_count := v_chuna_count + v_item_times;
      END IF;
      IF v_item_code = '40031' THEN
        v_has_complex_chuna := TRUE;
        v_complex_chuna_count := v_complex_chuna_count + v_item_times;
      END IF;
      IF v_item_code IN ('40040','40041','40042','40043','40044') THEN
        v_has_yakcim := TRUE;
        v_yakcim_count := v_yakcim_count + v_item_times;
      END IF;
      IF v_item_code IN ('40050','40051','40052','40053') THEN
        v_has_cheop := TRUE;
        v_cheop_days := v_cheop_days + v_item_times;
      END IF;
      IF v_item_code = '40060' THEN v_has_doin := TRUE; END IF;
      IF v_fee.category = '물리치료' THEN v_physio_count := v_physio_count + 1; END IF;
      IF v_fee.category = '검사' THEN v_exam_count := v_exam_count + 1; END IF;
    ELSE
      v_issues := v_issues || jsonb_build_object(
        'id', 'K-01', 'risk', 'med',
        'title', '미등록 수가코드',
        'body', format('코드 %s이(가) 수가 목록에 없습니다.', v_item_code),
        'fix', '수가 코드를 확인하세요.'
      );
    END IF;
  END LOOP;

  v_cat_count := array_length(v_cat_set, 1);
  IF v_cat_count IS NULL THEN v_cat_count := 0; END IF;

  -- 약침 주간 한도
  IF v_yakcim_count > 0 THEN
    v_weeks := GREATEST(1, COALESCE(CEIL(v_days::NUMERIC / 7), 4));
    IF v_yakcim_count > v_weeks * 3 THEN
      v_issues := v_issues || jsonb_build_object(
        'id', 'B-03', 'risk', 'high',
        'title', '약침 주간 한도 초과 가능성',
        'body', format('약침 총 %s회 — 주 3회 기준 %s주간 최대 %s회', v_yakcim_count, v_weeks, v_weeks * 3),
        'fix', '약침 시행 횟수가 주 3회를 초과하지 않는지 주단위로 확인하세요.'
      );
    END IF;
  END IF;

  -- 첩약 일수
  IF v_has_cheop AND v_cheop_days > 7 THEN
    v_issues := v_issues || jsonb_build_object(
      'id', 'B-05', 'risk', 'med',
      'title', '첩약 처방 일수 확인',
      'body', format('첩약 %s일분 — 7일 초과 처방 시 사유 확인 필요', v_cheop_days),
      'fix', '첩약 7일 초과 처방 사유를 진료기록부에 기재하세요.'
    );
  END IF;

  -- 다종시술
  IF v_cat_count >= 3 THEN
    v_issues := v_issues || jsonb_build_object(
      'id', 'M-01', 'risk', 'high',
      'title', format('다종시술 (%s종) — 삭감 가능성 높음', v_cat_count),
      'body', format('%s개 카테고리: %s', v_cat_count, array_to_string(v_cat_set, ', ')),
      'fix', '각 시술의 개별 적응증과 동시 시행 필요성을 진료기록부에 기재하세요.'
    );
  END IF;

  -- 8주 초과
  IF v_days >= 56 THEN
    v_issues := v_issues || jsonb_build_object(
      'id', 'T-01', 'risk', 'high',
      'title', '8주(56일) 초과 치료',
      'body', format('사고일로부터 %s일 경과', v_days),
      'fix', '치료 경과와 호전도를 객관적 지표(VAS, ROM 등)로 작성한 소견서를 준비하세요.'
    );
  END IF;

  -- 진단코드 확인
  IF p_diagnosis IS NOT NULL AND LENGTH(p_diagnosis) > 0 THEN
    IF LEFT(UPPER(p_diagnosis), 1) NOT IN ('S','T','M','G') THEN
      v_issues := v_issues || jsonb_build_object(
        'id', 'J-01', 'risk', 'med',
        'title', '비사고 관련 진단코드 가능성',
        'body', format('진단코드 %s', p_diagnosis),
        'fix', '자동차보험 청구에 적합한 진단코드인지 확인하세요.'
      );
    END IF;
  END IF;

  -- 입원
  IF p_is_admitted THEN
    v_issues := v_issues || jsonb_build_object(
      'id', 'D-01', 'risk', 'med',
      'title', '입원 적정성 확인',
      'body', '입원 치료로 청구됨',
      'fix', '외래 치료로 불충분한 사유와 입원의 의학적 필요성을 기재하세요.'
    );
  END IF;

  -- DB 기반 조합 규칙 매칭
  v_ctx := jsonb_build_object(
    'hasChuna', v_has_chuna, 'hasYakcim', v_has_yakcim,
    'hasCheop', v_has_cheop, 'hasDoin', v_has_doin,
    'hasComplexChuna', v_has_complex_chuna,
    'chunaCount', v_chuna_count, 'yakcimCount', v_yakcim_count,
    'complexChunaCount', v_complex_chuna_count,
    'cheopDays', v_cheop_days, 'physioCount', v_physio_count,
    'examCount', v_exam_count, 'catCount', v_cat_count,
    'isAdmit', p_is_admitted, 'daysBetween', v_days
  );

  FOR v_rule IN SELECT * FROM combo_rules WHERE is_active = TRUE ORDER BY sort_order
  LOOP
    -- match_conditions 평가
    IF check_combo_match(v_rule.match_conditions, v_ctx) THEN
      v_issues := v_issues || jsonb_build_object(
        'id', v_rule.rule_id, 'risk', v_rule.risk_level,
        'title', v_rule.label,
        'body', format_combo_body(v_rule.body_template, v_ctx),
        'fix', v_rule.fix_guide,
        'checklist', to_jsonb(v_rule.checklist)
      );
    END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'issues', v_issues,
    'issueCount', jsonb_array_length(v_issues),
    'context', v_ctx
  );
END;
$$;

-- ────────────────────────────────────────────────────────────
-- 12. 조합 규칙 매칭 헬퍼 함수
-- ────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION check_combo_match(
  p_conditions JSONB,
  p_ctx JSONB
)
RETURNS BOOLEAN
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
  v_req JSONB;
  v_key TEXT;
  v_op TEXT;
  v_val TEXT;
  v_ctx_val TEXT;
BEGIN
  -- conditions: {"requires": [{"key": "hasChuna", "op": "eq", "val": true}, ...]}
  IF p_conditions ? 'requires' THEN
    FOR v_req IN SELECT * FROM jsonb_array_elements(p_conditions->'requires')
    LOOP
      v_key := v_req->>'key';
      v_op := COALESCE(v_req->>'op', 'eq');
      v_val := v_req->>'val';
      v_ctx_val := p_ctx->>v_key;

      IF v_ctx_val IS NULL THEN RETURN FALSE; END IF;

      CASE v_op
        WHEN 'eq' THEN
          IF v_ctx_val != v_val THEN RETURN FALSE; END IF;
        WHEN 'gt' THEN
          IF (v_ctx_val::NUMERIC) <= (v_val::NUMERIC) THEN RETURN FALSE; END IF;
        WHEN 'gte' THEN
          IF (v_ctx_val::NUMERIC) < (v_val::NUMERIC) THEN RETURN FALSE; END IF;
        ELSE
          RETURN FALSE;
      END CASE;
    END LOOP;
  END IF;

  RETURN TRUE;
END;
$$;

-- ────────────────────────────────────────────────────────────
-- 13. 본문 템플릿 포매팅 헬퍼
-- ────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION format_combo_body(
  p_template TEXT,
  p_ctx JSONB
)
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
  v_result TEXT := p_template;
BEGIN
  v_result := REPLACE(v_result, '{chunaCount}', COALESCE(p_ctx->>'chunaCount', '0'));
  v_result := REPLACE(v_result, '{yakcimCount}', COALESCE(p_ctx->>'yakcimCount', '0'));
  v_result := REPLACE(v_result, '{complexChunaCount}', COALESCE(p_ctx->>'complexChunaCount', '0'));
  v_result := REPLACE(v_result, '{cheopDays}', COALESCE(p_ctx->>'cheopDays', '0'));
  v_result := REPLACE(v_result, '{physioCount}', COALESCE(p_ctx->>'physioCount', '0'));
  v_result := REPLACE(v_result, '{examCount}', COALESCE(p_ctx->>'examCount', '0'));
  v_result := REPLACE(v_result, '{catCount}', COALESCE(p_ctx->>'catCount', '0'));
  v_result := REPLACE(v_result, '{daysBetween}', COALESCE(p_ctx->>'daysBetween', '0'));
  RETURN v_result;
END;
$$;

-- ────────────────────────────────────────────────────────────
-- 14. 상병-진료법 매칭 RPC
-- ────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION match_diagnosis_treatments(
  p_diagnosis_code TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_map RECORD;
  v_treatments JSONB := '[]'::JSONB;
  v_prescriptions JSONB := '[]'::JSONB;
  v_prefix TEXT;
BEGIN
  v_prefix := SPLIT_PART(p_diagnosis_code, '.', 1);

  -- 정확 매칭 먼저, 없으면 상위코드 매칭
  SELECT * INTO v_map FROM diagnosis_treatment_map
    WHERE diagnosis_code = p_diagnosis_code
    LIMIT 1;

  IF v_map IS NULL THEN
    SELECT * INTO v_map FROM diagnosis_treatment_map
      WHERE diagnosis_code = v_prefix
      LIMIT 1;
  END IF;

  IF v_map IS NULL THEN
    RETURN jsonb_build_object('matched', FALSE, 'message', '매칭되는 진료 가이드가 없습니다.');
  END IF;

  v_treatments := v_map.recommended_treatments;

  -- 관련 약처방 조회
  SELECT COALESCE(jsonb_agg(tp.recommended_prescriptions), '[]'::JSONB)
  INTO v_prescriptions
  FROM treatment_prescription_map tp
  WHERE tp.diagnosis_codes && ARRAY[p_diagnosis_code, v_prefix];

  RETURN jsonb_build_object(
    'matched', TRUE,
    'diagnosis_code', v_map.diagnosis_code,
    'diagnosis_name', v_map.diagnosis_name,
    'body_region', v_map.body_region,
    'recommended_treatments', v_treatments,
    'contraindicated_treatments', COALESCE(v_map.contraindicated_treatments, '[]'::JSONB),
    'typical_duration_weeks', v_map.typical_duration_weeks,
    'typical_frequency', v_map.typical_frequency,
    'insurance_notes', v_map.insurance_notes,
    'recommended_prescriptions', v_prescriptions
  );
END;
$$;
