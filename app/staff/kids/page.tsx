import { KidsPageClient } from '@/components/kids/KidsPageClient';
import { createClient } from '@/utils/supabase/server';
import { cookies } from 'next/headers';
import { redirect } from 'next/navigation';
import { getChildrenGroupedByRoom } from '@/app/_actions/children';

export default async function KidsPage() {
  const cookieStore = await cookies();
  const supabase = createClient(cookieStore);

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    redirect('/login');
  }

  const groupedData = await getChildrenGroupedByRoom();

  return (
    <div className="max-w-[880px] w-full mx-auto px-5 md:px-10 pt-16 md:pt-[34px] pb-20">
      <KidsPageClient groupedData={groupedData} />
    </div>
  );
}
