-- Pitch Arena — run once in the Supabase SQL Editor
-- https://supabase.com/dashboard/project/kkcvenwmegtnbpkpcfzc/sql/new

CREATE TABLE IF NOT EXISTS profiles (
  id uuid PRIMARY KEY REFERENCES auth.users ON DELETE CASCADE,
  email text NOT NULL,
  display_name text DEFAULT '',
  avatar_url text DEFAULT '',
  bio text DEFAULT '',
  role text NOT NULL DEFAULT 'entrepreneur' CHECK (role IN ('entrepreneur', 'reviewer')),
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);

CREATE TABLE IF NOT EXISTS pitches (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  title text NOT NULL,
  target_audience text NOT NULL,
  pain_point text NOT NULL,
  product_description text NOT NULL,
  elevator_pitch text NOT NULL,
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'published')),
  ai_processing_status text DEFAULT 'pending' CHECK (ai_processing_status IN ('pending', 'processing', 'completed', 'failed')),
  ai_processing_started_at timestamptz,
  ai_processing_completed_at timestamptz,
  ai_processing_error text,
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);

CREATE TABLE IF NOT EXISTS ai_feedback (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  pitch_id uuid NOT NULL REFERENCES pitches(id) ON DELETE CASCADE,
  strengths jsonb DEFAULT '[]'::jsonb,
  weaknesses jsonb DEFAULT '[]'::jsonb,
  recommendations jsonb DEFAULT '[]'::jsonb,
  overall_score integer DEFAULT 5 CHECK (overall_score >= 1 AND overall_score <= 10),
  created_at timestamptz DEFAULT now(),
  UNIQUE(pitch_id)
);

CREATE TABLE IF NOT EXISTS votes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  pitch_id uuid NOT NULL REFERENCES pitches(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  vote_type text NOT NULL CHECK (vote_type IN ('interesting', 'needs_work')),
  created_at timestamptz DEFAULT now(),
  UNIQUE(pitch_id, user_id)
);

CREATE INDEX IF NOT EXISTS idx_pitches_user_id ON pitches(user_id);
CREATE INDEX IF NOT EXISTS idx_pitches_status ON pitches(status);
CREATE INDEX IF NOT EXISTS idx_pitches_created_at ON pitches(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_pitches_ai_processing_status ON pitches(ai_processing_status);
CREATE INDEX IF NOT EXISTS idx_votes_pitch_id ON votes(pitch_id);
CREATE INDEX IF NOT EXISTS idx_votes_user_id ON votes(user_id);
CREATE INDEX IF NOT EXISTS idx_ai_feedback_pitch_id ON ai_feedback(pitch_id);

ALTER TABLE profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE pitches ENABLE ROW LEVEL SECURITY;
ALTER TABLE ai_feedback ENABLE ROW LEVEL SECURITY;
ALTER TABLE votes ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view all profiles" ON profiles;
CREATE POLICY "Users can view all profiles"
  ON profiles FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS "Users can insert own profile" ON profiles;
CREATE POLICY "Users can insert own profile"
  ON profiles FOR INSERT TO authenticated WITH CHECK (auth.uid() = id);

DROP POLICY IF EXISTS "Users can update own profile" ON profiles;
CREATE POLICY "Users can update own profile"
  ON profiles FOR UPDATE TO authenticated USING (auth.uid() = id) WITH CHECK (auth.uid() = id);

DROP POLICY IF EXISTS "Users can view published pitches" ON pitches;
CREATE POLICY "Users can view published pitches"
  ON pitches FOR SELECT TO authenticated USING (status = 'published');

DROP POLICY IF EXISTS "Users can view own drafts" ON pitches;
CREATE POLICY "Users can view own drafts"
  ON pitches FOR SELECT TO authenticated USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can insert own pitches" ON pitches;
CREATE POLICY "Users can insert own pitches"
  ON pitches FOR INSERT TO authenticated WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can update own pitches" ON pitches;
CREATE POLICY "Users can update own pitches"
  ON pitches FOR UPDATE TO authenticated USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can delete own pitches" ON pitches;
CREATE POLICY "Users can delete own pitches"
  ON pitches FOR DELETE TO authenticated USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can view feedback for published pitches" ON ai_feedback;
CREATE POLICY "Users can view feedback for published pitches"
  ON ai_feedback FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM pitches
      WHERE pitches.id = ai_feedback.pitch_id
      AND (pitches.status = 'published' OR pitches.user_id = auth.uid())
    )
  );

DROP POLICY IF EXISTS "Service role can insert feedback" ON ai_feedback;
CREATE POLICY "Service role can insert feedback"
  ON ai_feedback FOR INSERT TO authenticated WITH CHECK (true);

DROP POLICY IF EXISTS "Users can view all votes" ON votes;
CREATE POLICY "Users can view all votes"
  ON votes FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS "Users can insert votes on others' pitches" ON votes;
CREATE POLICY "Users can insert votes on others' pitches"
  ON votes FOR INSERT TO authenticated
  WITH CHECK (
    auth.uid() = user_id
    AND NOT EXISTS (
      SELECT 1 FROM pitches
      WHERE pitches.id = pitch_id
      AND pitches.user_id = auth.uid()
    )
  );

DROP POLICY IF EXISTS "Users can update own votes" ON votes;
CREATE POLICY "Users can update own votes"
  ON votes FOR UPDATE TO authenticated USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can delete own votes" ON votes;
CREATE POLICY "Users can delete own votes"
  ON votes FOR DELETE TO authenticated USING (auth.uid() = user_id);

CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS update_profiles_updated_at ON profiles;
CREATE TRIGGER update_profiles_updated_at
  BEFORE UPDATE ON profiles
  FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

DROP TRIGGER IF EXISTS update_pitches_updated_at ON pitches;
CREATE TRIGGER update_pitches_updated_at
  BEFORE UPDATE ON pitches
  FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.profiles (id, email, display_name, role)
  VALUES (
    NEW.id,
    COALESCE(NEW.email, ''),
    COALESCE(NEW.raw_user_meta_data->>'display_name', ''),
    CASE
      WHEN NEW.raw_user_meta_data->>'role' IN ('entrepreneur', 'reviewer')
        THEN NEW.raw_user_meta_data->>'role'
      ELSE 'entrepreneur'
    END
  )
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();
