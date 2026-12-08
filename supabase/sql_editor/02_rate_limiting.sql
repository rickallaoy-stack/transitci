-- Table pour le rate-limiting persistant et global par appareil / IP
CREATE TABLE IF NOT EXISTS public.api_rate_limits (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    identifier VARCHAR(255) NOT NULL,
    endpoint VARCHAR(100) NOT NULL,
    request_count INT NOT NULL DEFAULT 1,
    window_start TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_api_rate_limits_lookup 
ON public.api_rate_limits (identifier, endpoint, window_start);

-- Fonction pour vérifier et incrémenter le rate limit (fenêtre glissante)
CREATE OR REPLACE FUNCTION public.check_and_increment_rate_limit(
    p_identifier VARCHAR(255),
    p_endpoint VARCHAR(100),
    p_max_requests INT,
    p_window_seconds INT
) RETURNS BOOLEAN AS $$
DECLARE
    v_record RECORD;
    v_now TIMESTAMPTZ := NOW();
    v_window_start TIMESTAMPTZ;
BEGIN
    v_window_start := v_now - (p_window_seconds || ' seconds')::INTERVAL;

    -- Nettoyer les vieux enregistrements
    DELETE FROM public.api_rate_limits 
    WHERE window_start < v_window_start;

    -- Chercher l'enregistrement actif
    SELECT * INTO v_record 
    FROM public.api_rate_limits
    WHERE identifier = p_identifier 
      AND endpoint = p_endpoint 
      AND window_start >= v_window_start
    FOR UPDATE;

    IF FOUND THEN
        IF v_record.request_count >= p_max_requests THEN
            RETURN FALSE;
        ELSE
            UPDATE public.api_rate_limits
            SET request_count = request_count + 1,
                updated_at = v_now
            WHERE id = v_record.id;
            RETURN TRUE;
        END IF;
    ELSE
        INSERT INTO public.api_rate_limits (identifier, endpoint, request_count, window_start)
        VALUES (p_identifier, p_endpoint, 1, v_now);
        RETURN TRUE;
    END IF;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;
