// 청구보감 — 상병-진료법-약처방 자동 매칭 Edge Function
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

interface MatchRequest {
  diagnosisCode: string;
  bodyRegion?: string;
}

serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const supabaseKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const supabase = createClient(supabaseUrl, supabaseKey);

    const { diagnosisCode, bodyRegion }: MatchRequest = await req.json();

    if (!diagnosisCode) {
      return new Response(
        JSON.stringify({ error: "diagnosisCode가 필요합니다." }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    // 1. 진단코드 → 추천 진료법 매칭
    const prefix = diagnosisCode.split(".")[0];

    // 정확 매칭 먼저
    let { data: diagMatch } = await supabase
      .from("diagnosis_treatment_map")
      .select("*")
      .eq("diagnosis_code", diagnosisCode)
      .limit(1)
      .single();

    // 없으면 상위코드
    if (!diagMatch) {
      const { data } = await supabase
        .from("diagnosis_treatment_map")
        .select("*")
        .eq("diagnosis_code", prefix)
        .limit(1)
        .single();
      diagMatch = data;
    }

    // 없으면 body_region으로
    if (!diagMatch && bodyRegion) {
      const { data } = await supabase
        .from("diagnosis_treatment_map")
        .select("*")
        .eq("body_region", bodyRegion)
        .limit(1)
        .single();
      diagMatch = data;
    }

    if (!diagMatch) {
      return new Response(
        JSON.stringify({
          matched: false,
          message: "매칭되는 진료 가이드가 없습니다. 수동 입력을 이용하세요.",
        }),
        { headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    // 2. 추천 진료법의 수가 정보 보강
    const treatmentCodes = (diagMatch.recommended_treatments || []).map(
      (t: any) => t.code
    );
    const { data: feeDetails } = await supabase
      .from("fee_standards")
      .select("*")
      .in("code", treatmentCodes);

    const feeMap = new Map(feeDetails?.map((f: any) => [f.code, f]) || []);
    const enrichedTreatments = (diagMatch.recommended_treatments || []).map(
      (t: any) => ({
        ...t,
        fee: feeMap.get(t.code) || null,
      })
    );

    // 3. 관련 약처방 조회
    const { data: prescriptions } = await supabase
      .from("treatment_prescription_map")
      .select("*")
      .overlaps("diagnosis_codes", [diagnosisCode, prefix]);

    return new Response(
      JSON.stringify({
        matched: true,
        diagnosis: {
          code: diagMatch.diagnosis_code,
          name: diagMatch.diagnosis_name,
          bodyRegion: diagMatch.body_region,
        },
        treatments: enrichedTreatments,
        contraindicatedTreatments: diagMatch.contraindicated_treatments || [],
        typicalDuration: {
          weeks: diagMatch.typical_duration_weeks,
          frequency: diagMatch.typical_frequency,
        },
        insuranceNotes: diagMatch.insurance_notes,
        prescriptions: (prescriptions || []).flatMap((p: any) => ({
          category: p.treatment_category,
          items: p.recommended_prescriptions,
          notes: p.notes,
        })),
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
