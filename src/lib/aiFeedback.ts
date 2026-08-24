import { supabase } from './supabase';

const AI_DISABLED_MESSAGE =
  'AI scoring is not enabled on this deployment. Your pitch is still live for community votes.';

export async function requestAiFeedback(pitchId: string): Promise<boolean> {
  const apiUrl = `${import.meta.env.VITE_SUPABASE_URL}/functions/v1/generate-pitch-feedback`;

  try {
    const response = await fetch(apiUrl, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${import.meta.env.VITE_SUPABASE_ANON_KEY}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ pitch_id: pitchId }),
    });

    if (response.ok) return true;
    throw new Error(`AI function returned ${response.status}`);
  } catch (error) {
    console.error('Error calling AI feedback function:', error);
    await supabase
      .from('pitches')
      .update({
        ai_processing_status: 'failed',
        ai_processing_error: AI_DISABLED_MESSAGE,
        ai_processing_completed_at: new Date().toISOString(),
      })
      .eq('id', pitchId);
    return false;
  }
}
