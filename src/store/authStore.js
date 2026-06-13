import { createContext, createElement, useCallback, useContext, useEffect, useMemo, useState } from 'react';
import * as authService from '../services/supabase/auth.js';
import { getProfile, upsertProfile } from '../services/supabase/profiles.js';
import { uploadAvatar } from '../services/supabase/storage.js';
import { isSupabaseConfigured } from '../config/supabase.js';
import { STORAGE_KEYS } from '../utils/constants.js';
import { validatePassword } from '../utils/passwordSecurity.js';

const AuthContext = createContext(null);

function readLocalProfile() {
  try {
    return JSON.parse(localStorage.getItem(STORAGE_KEYS.PROFILE) ?? 'null');
  } catch {
    return null;
  }
}

function writeLocalProfile(profile) {
  localStorage.setItem(STORAGE_KEYS.PROFILE, JSON.stringify(profile));
}

export function AuthProvider({ children }) {
  const [session, setSession] = useState(null);
  const [profile, setProfile] = useState(readLocalProfile);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let mounted = true;
    authService.getSession().then(async ({ data }) => {
      if (!mounted) return;
      setSession(data.session);
      if (data.session?.user) {
        const response = await getProfile(data.session.user.id);
        setProfile(response.data ?? null);
      } else if (isSupabaseConfigured) {
        localStorage.removeItem(STORAGE_KEYS.PROFILE);
        setProfile(null);
      }
      setLoading(false);
    });

    const subscription = authService.onAuthChange(async (nextSession) => {
      setSession(nextSession);
      if (nextSession?.user) {
        const response = await getProfile(nextSession.user.id);
        setProfile(response.data ?? null);
      } else if (isSupabaseConfigured) {
        setProfile(null);
      }
    });

    return () => {
      mounted = false;
      subscription.unsubscribe();
    };
  }, []);

  const register = useCallback(async (payload) => {
    const passwordCheck = validatePassword(payload.password);
    if (!passwordCheck.valid) return { data: null, error: new Error(passwordCheck.message) };

    if (!isSupabaseConfigured) {
      const localProfile = {
        id: 'local-user',
        username: payload.username || payload.email.split('@')[0],
        email: payload.email,
        wins: 0,
        losses: 0,
        draws: 0,
      };
      writeLocalProfile(localProfile);
      setProfile(localProfile);
      setSession({ user: { id: 'local-user', email: payload.email } });
      return { data: { user: localProfile }, error: null };
    }

    const response = await authService.register(payload);
    if (!response.error && response.data?.user) {
      const nextProfile = {
        id: response.data.user.id,
        username: payload.username,
        wins: 0,
        losses: 0,
        draws: 0,
      };
      await upsertProfile(nextProfile);
      setProfile(nextProfile);
    }
    return response;
  }, []);

  const login = useCallback(async (payload) => {
    if (!isSupabaseConfigured) {
      const localProfile = {
        id: 'local-user',
        username: payload.email.split('@')[0],
        email: payload.email,
        wins: 0,
        losses: 0,
        draws: 0,
      };
      writeLocalProfile(localProfile);
      setProfile(localProfile);
      setSession({ user: { id: 'local-user', email: payload.email } });
      return { data: { user: localProfile }, error: null };
    }
    return authService.login(payload);
  }, []);

  const logout = useCallback(async () => {
    localStorage.removeItem(STORAGE_KEYS.PROFILE);
    setProfile(null);
    setSession(null);
    return authService.logout();
  }, []);

  const updateProfile = useCallback(
    async (patch) => {
      const nextProfile = { ...(profile ?? {}), ...patch, id: profile?.id ?? session?.user?.id ?? 'local-user' };
      if (isSupabaseConfigured && session?.user) {
        const response = await upsertProfile(nextProfile);
        if (!response.error) setProfile(response.data);
        return response;
      }
      writeLocalProfile(nextProfile);
      setProfile(nextProfile);
      return { data: nextProfile, error: null };
    },
    [profile, session],
  );

  const uploadProfileAvatar = useCallback(
    async (file) => {
      const userId = session?.user?.id ?? profile?.id;
      const response = await uploadAvatar(userId, file);
      if (!response.error && response.data?.publicUrl) {
        await updateProfile({ avatar_url: response.data.publicUrl });
      }
      return response;
    },
    [profile, session, updateProfile],
  );

  const value = useMemo(
    () => ({
      user: session?.user ?? (profile ? { id: profile.id, email: profile.email } : null),
      session,
      profile,
      loading,
      isAuthenticated: Boolean(session || profile),
      register,
      login,
      logout,
      forgotPassword: authService.forgotPassword,
      updateProfile,
      uploadProfileAvatar,
    }),
    [session, profile, loading, register, login, logout, updateProfile, uploadProfileAvatar],
  );

  return createElement(AuthContext.Provider, { value }, children);
}

export function useAuthStore() {
  const context = useContext(AuthContext);
  if (!context) throw new Error('useAuthStore must be used inside AuthProvider.');
  return context;
}
