// 청구보감 — 서버사이드 청구 점검 Edge Function
// Supabase Edge Function (Deno runtime)
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

interface ClaimItem {
  code: string;
  times: number;
  price: number;
}

interface CheckRequest {
  items: ClaimItem[];
  diagnosis?: string;
  accidentDate?: string;
  claimDate?: string;
  isAdmitted?: boolean;
}

serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const supabaseKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const supabase = createClient(supabaseUrl, supabaseKey);

    const body: CheckRequest = await req.json();
    const { items, diagnosis, accidentDate, claimDate, isAdmitted } = body;

    if (!items || !Array.isArray(items) || items.length === 0) {
      return new Response(
        JSON.stringify({ error: "items 배열이 필요합니다." }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    // DB에서 수가 기준 로드
    const { data: feeData } = await supabase.from("fee_standards").select("*");
    const feeMap = new Map(feeData?.map((f: any) => [f.code, f]) || []);

    // DB에서 조합 규칙 로드
    const { data: comboRules } = await supabase
      .from("combo_rules")
      .select("*")
      .eq("is_active", true)
      .order("sort_order");

    // 기간 계산
    const days = accidentDate && claimDate
      ? Math.ceil((new Date(claimDate).getTime() - new Date(accidentDate).getTime()) / 86400000)
      : 0;

    const issues: any[] = [];
    const catSet = new Set<string>();

    // 플래그
    let hasChuna = false, hasYakcim = false, hasCheop = false;
    let hasDoin = false, hasComplexChuna = false;
    let chunaCount = 0, yakcimCount = 0, complexChunaCount = 0;
    let cheopDays = 0, physioCount = 0, examCount = 0;

    // 항목별 검증
    for (const item of items) {
      const fee = feeMap.get(item.code) as any;
      if (!fee) {
        issues.push({
          id: "K-01", risk: "med",
          title: "미등록 수가코드",
          body: `코드 ${item.code}이(가) 수가 목록에 없습니다.`,
          fix: "수가 코드를 확인하세요.",
        });
        continue;
      }

      catSet.add(fee.category);

      // 단가 확인
      if (item.price > 0 && fee.price > 0 && item.price > fee.price * 1.05) {
        issues.push({
          id: "A-01", risk: "high",
          title: "단가 차이 확인 필요",
          body: `${fee.name}(${item.code}): 입력 ${item.price.toLocaleString()}원 → 기준 ${fee.price.toLocaleString()}원`,
          fix: "최신 고시 단가를 확인하여 금액을 재산정하세요.",
        });
      }

      // 일일 한도
      if (fee.daily_limit && item.times > fee.daily_limit * 31) {
        issues.push({
          id: "B-01", risk: "med",
          title: "일일 한도 초과 가능성",
          body: `${fee.name}(${item.code}): ${item.times}회 — 일 ${fee.daily_limit}회 기준 대비 초과 가능성`,
          fix: "청구 기간 대비 일일 허용 횟수를 확인하세요.",
        });
      }

      // 플래그 세팅
      if (["40030", "40031", "40032", "40033", "40034"].includes(item.code)) {
        hasChuna = true;
        chunaCount += item.times;
      }
      if (item.code === "40031") {
        hasComplexChuna = true;
        complexChunaCount += item.times;
      }
      if (["40040", "40041", "40042", "40043", "40044"].includes(item.code)) {
        hasYakcim = true;
        yakcimCount += item.times;
      }
      if (["40050", "40051", "40052", "40053"].includes(item.code)) {
        hasCheop = true;
        cheopDays += item.times;
      }
      if (item.code === "40060") hasDoin = true;
      if (fee.category === "물리치료") physioCount++;
      if (fee.category === "검사") examCount++;
    }

    const catCount = catSet.size;

    // 약침 주간 한도
    if (yakcimCount > 0) {
      const weeks = Math.max(1, days > 0 ? Math.ceil(days / 7) : 4);
      if (yakcimCount > weeks * 3) {
        issues.push({
          id: "B-03", risk: "high",
          title: "약침 주간 한도 초과 가능성",
          body: `약침 총 ${yakcimCount}회 — 주 3회 기준 ${weeks}주간 최대 ${weeks * 3}회`,
          fix: "약침 시행 횟수가 주 3회를 초과하지 않는지 주단위로 확인하세요.",
        });
      }
    }

    // 첩약 일수
    if (hasCheop && cheopDays > 7) {
      issues.push({
        id: "B-05", risk: "med",
        title: "첩약 처방 일수 확인",
        body: `첩약 ${cheopDays}일분 — 7일 초과 처방 시 사유 확인 필요`,
        fix: "첩약 7일 초과 처방 사유를 진료기록부에 기재하세요.",
      });
    }

    // 다종시술
    if (catCount >= 3) {
      issues.push({
        id: "M-01", risk: "high",
        title: `다종시술 (${catCount}종) — 삭감 가능성 높음`,
        body: `${catCount}개 카테고리: ${[...catSet].join(", ")}`,
        fix: "각 시술의 개별 적응증과 동시 시행 필요성을 진료기록부에 기재하세요.",
      });
    }

    // 8주 초과
    if (days >= 56) {
      issues.push({
        id: "T-01", risk: "high",
        title: "8주(56일) 초과 치료",
        body: `사고일로부터 ${days}일 경과`,
        fix: "치료 경과와 호전도를 객관적 지표(VAS, ROM 등)로 작성한 소견서를 준비하세요.",
      });
    }

    // 진단코드 확인
    if (diagnosis) {
      const prefix = diagnosis.charAt(0).toUpperCase();
      if (!["S", "T", "M", "G"].includes(prefix)) {
        issues.push({
          id: "J-01", risk: "med",
          title: "비사고 관련 진단코드 가능성",
          body: `진단코드 ${diagnosis}`,
          fix: "자동차보험 청구에 적합한 진단코드인지 확인하세요.",
        });
      }
    }

    // 입원
    if (isAdmitted) {
      issues.push({
        id: "D-01", risk: "med",
        title: "입원 적정성 확인",
        body: "입원 치료로 청구됨",
        fix: "외래 치료로 불충분한 사유와 입원의 의학적 필요성을 기재하세요.",
      });
    }

    // DB 조합 규칙 매칭
    const ctx: Record<string, any> = {
      hasChuna, hasYakcim, hasCheop, hasDoin, hasComplexChuna,
      chunaCount, yakcimCount, complexChunaCount, cheopDays,
      physioCount, examCount, catCount, isAdmit: isAdmitted, daysBetween: days,
    };

    for (const rule of comboRules || []) {
      if (matchComboRule(rule.match_conditions, ctx)) {
        issues.push({
          id: rule.rule_id,
          risk: rule.risk_level,
          title: rule.label,
          body: formatBody(rule.body_template, ctx),
          fix: rule.fix_guide,
          checklist: rule.checklist,
        });
      }
    }

    // 상병-진료법 자동 매칭
    let matchedTreatments = null;
    if (diagnosis) {
      const { data: matchData } = await supabase.rpc("match_diagnosis_treatments", {
        p_diagnosis_code: diagnosis,
      });
      if (matchData?.matched) {
        matchedTreatments = matchData;
      }
    }

    // 위험도 점수 (0-10)
    const highCount = issues.filter((i) => i.risk === "high").length;
    const medCount = issues.filter((i) => i.risk === "med").length;
    const riskScore = Math.min(10, highCount * 2.5 + medCount * 1.0);

    return new Response(
      JSON.stringify({
        issues,
        issueCount: issues.length,
        riskScore: Math.round(riskScore * 10) / 10,
        context: ctx,
        matchedTreatments,
        totalAmount: items.reduce((s, i) => s + i.price * i.times, 0),
      }),
      { headers: { ...corsHeaders, "Content-Type": "application/json" } }
    );
  } catch (err) {
    return new Response(
      JSON.stringify({ error: (err as Error).message }),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } }
    );
  }
});

function matchComboRule(conditions: any, ctx: Record<string, any>): boolean {
  if (!conditions?.requires) return false;
  for (const req of conditions.requires) {
    const ctxVal = ctx[req.key];
    if (ctxVal === undefined || ctxVal === null) return false;
    const op = req.op || "eq";
    const val = req.val;
    switch (op) {
      case "eq":
        if (String(ctxVal) !== String(val)) return false;
        break;
      case "gt":
        if (Number(ctxVal) <= Number(val)) return false;
        break;
      case "gte":
        if (Number(ctxVal) < Number(val)) return false;
        break;
      default:
        return false;
    }
  }
  return true;
}

function formatBody(template: string, ctx: Record<string, any>): string {
  return template.replace(/\{(\w+)\}/g, (_, key) => String(ctx[key] ?? "0"));
}
