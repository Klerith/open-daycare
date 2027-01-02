'use server';

import { createClient } from '@/utils/supabase/server';
import { revalidatePath } from 'next/cache';
import { cookies } from 'next/headers';
import { getTodayISO, normalizeAllergyTag } from '@/app/_lib/kid-utils';

export interface Room {
  id: string;
  daycare_id: string;
  name: string;
  created_at: string;
}

export interface Child {
  id: string;
  room_id: string;
  full_name: string;
  birth_date: string;
  enrolled_at: string;
  medical_notes: string | null;
  allergy_tags: string[];
  photo_consent: boolean;
  status: 'active' | 'archived';
  created_at: string;
  updated_at: string;
}

export interface ChildWithRoom extends Child {
  room_name: string | null;
}

export interface CreateChildInput {
  room_id: string;
  full_name: string;
  birth_date: string;
  enrolled_at: string;
  medical_notes?: string;
  allergy_tags?: string[];
  photo_consent?: boolean;
}

export interface RoomGroup {
  room: Room;
  children: Child[];
}

const ISO_DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

async function getSupabase() {
  const cookieStore = await cookies();
  return createClient(cookieStore);
}

function isValidISODate(value: string): boolean {
  if (!ISO_DATE_RE.test(value)) return false;
  const [year, month, day] = value.split('-').map(Number);
  const date = new Date(Date.UTC(year, month - 1, day));
  return (
    date.getUTCFullYear() === year &&
    date.getUTCMonth() === month - 1 &&
    date.getUTCDate() === day
  );
}

export async function getChildrenGroupedByRoom(): Promise<RoomGroup[]> {
  const supabase = await getSupabase();

  const [roomsResult, childrenResult] = await Promise.all([
    supabase.from('rooms').select('*').order('name'),
    supabase
      .from('children')
      .select('*')
      .eq('status', 'active')
      .order('full_name'),
  ]);

  if (roomsResult.error) throw roomsResult.error;
  if (childrenResult.error) throw childrenResult.error;

  const children = (childrenResult.data ?? []) as Child[];

  return ((roomsResult.data ?? []) as Room[]).map((room) => ({
    room,
    children: children.filter((child) => child.room_id === room.id),
  }));
}

export async function getChildById(id: string): Promise<ChildWithRoom | null> {
  const supabase = await getSupabase();

  const { data, error } = await supabase
    .from('children')
    .select('*, rooms(name)')
    .eq('id', id)
    .maybeSingle();

  if (error) throw error;
  if (!data) return null;

  const { rooms, ...child } = data as Child & { rooms: { name: string } | null };
  return { ...child, room_name: rooms?.name ?? null };
}

export async function createChild(input: CreateChildInput): Promise<Child> {
  const supabase = await getSupabase();

  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) throw new Error('No autenticado');

  const { data: profile, error: profileError } = await supabase
    .from('users')
    .select('daycare_id, role')
    .eq('id', user.id)
    .single();

  if (profileError || !profile?.daycare_id) {
    throw new Error('No se pudo verificar tu perfil');
  }
  if (profile.role !== 'staff' && profile.role !== 'admin') {
    throw new Error('Sin permisos para crear niños');
  }

  const fullName = input.full_name.trim();
  if (!fullName) throw new Error('El nombre es obligatorio');

  const today = getTodayISO();
  if (!isValidISODate(input.birth_date) || input.birth_date > today) {
    throw new Error('La fecha de nacimiento no es válida');
  }
  if (!isValidISODate(input.enrolled_at) || input.enrolled_at < input.birth_date) {
    throw new Error('La fecha de ingreso no es válida');
  }

  const { data: room, error: roomError } = await supabase
    .from('rooms')
    .select('id')
    .eq('id', input.room_id)
    .eq('daycare_id', profile.daycare_id)
    .maybeSingle();

  if (roomError) throw roomError;
  if (!room) throw new Error('La sala seleccionada no es válida');

  const allergyTags = [
    ...new Set((input.allergy_tags ?? []).map(normalizeAllergyTag).filter(Boolean)),
  ];

  const { data, error } = await supabase
    .from('children')
    .insert({
      room_id: input.room_id,
      full_name: fullName,
      birth_date: input.birth_date,
      enrolled_at: input.enrolled_at,
      medical_notes: input.medical_notes?.trim() || null,
      allergy_tags: allergyTags,
      photo_consent: input.photo_consent ?? true,
      status: 'active',
    })
    .select()
    .single();

  if (error) throw error;

  revalidatePath('/staff/kids');

  return data as Child;
}
