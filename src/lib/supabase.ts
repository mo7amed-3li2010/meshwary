import { createClient } from '@supabase/supabase-js';
const url = import.meta.env.VITE_SUPABASE_URL as string | undefined;
const key = import.meta.env.VITE_SUPABASE_ANON_KEY as string | undefined;
export const isConfigured = Boolean(url && key && !url.includes('YOUR_PROJECT'));
export const supabase = createClient(url || 'https://placeholder.supabase.co', key || 'placeholder-key');
export type Role = 'customer' | 'courier' | 'admin';
export type OrderStatus = 'waiting'|'accepted'|'pickup'|'on_way'|'delivered'|'cancelled';
export const statusText: Record<OrderStatus,string> = {waiting:'في انتظار مندوب',accepted:'تم القبول',pickup:'جاري الاستلام',on_way:'في الطريق إليك',delivered:'تم التسليم',cancelled:'ملغي'};
export const money = (n:number) => new Intl.NumberFormat('ar-EG',{style:'currency',currency:'EGP',maximumFractionDigits:0}).format(n);