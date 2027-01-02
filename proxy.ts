import { type NextRequest, NextResponse } from 'next/server';
import { createClient } from '@/utils/supabase/middleware';

const publicRoutes = ['/login', '/activate'];

const staffRoutes = ['/staff'];
const familyRoutes = ['/family'];

const SESSION_CACHE_HEADERS = ['cache-control', 'expires', 'pragma'];

function isStaffRoute(pathname: string) {
  return staffRoutes.some((route) => pathname === route || pathname.startsWith(route + '/'));
}

function isFamilyRoute(pathname: string) {
  return familyRoutes.some((route) => pathname === route || pathname.startsWith(route + '/'));
}

// Un redirect sin las cookies refrescadas desincroniza la sesión del navegador
function redirectWithSession(url: URL, sessionResponse: NextResponse) {
  const redirectResponse = NextResponse.redirect(url);
  sessionResponse.cookies.getAll().forEach((cookie) => {
    redirectResponse.cookies.set(cookie);
  });
  SESSION_CACHE_HEADERS.forEach((header) => {
    const value = sessionResponse.headers.get(header);
    if (value) redirectResponse.headers.set(header, value);
  });
  return redirectResponse;
}

export async function proxy(request: NextRequest) {
  const { supabase, response } = createClient(request);
  const {
    data: { user },
  } = await supabase.auth.getUser();

  const pathname = request.nextUrl.pathname;
  const isPublicRoute = publicRoutes.some(
    (route) => pathname === route || pathname.startsWith(route + '/'),
  );

  if (isPublicRoute && user) {
    return redirectWithSession(new URL('/', request.url), response);
  }

  if (!isPublicRoute && !user) {
    return redirectWithSession(new URL('/login', request.url), response);
  }

  if (!user) {
    return response;
  }

  const { data: userData } = await supabase
    .from('users')
    .select('role')
    .eq('id', user.id)
    .single();

  const role = userData?.role as 'staff' | 'admin' | 'parent' | undefined;
  const isParent = role === 'parent';
  const isStaffOrAdmin = role === 'staff' || role === 'admin';

  // Sesión sin rol válido en public.users: se cierra y vuelve a /login
  if (!isParent && !isStaffOrAdmin) {
    await supabase.auth.signOut();
    return redirectWithSession(new URL('/login', request.url), response);
  }

  if (pathname === '/' || pathname === '') {
    if (isParent) {
      return redirectWithSession(new URL('/family', request.url), response);
    }
    if (isStaffOrAdmin) {
      return redirectWithSession(new URL('/staff', request.url), response);
    }
  }

  if (isStaffRoute(pathname) && isParent) {
    return redirectWithSession(new URL('/family', request.url), response);
  }

  if (isFamilyRoute(pathname) && isStaffOrAdmin) {
    return redirectWithSession(new URL('/staff', request.url), response);
  }

  return response;
}

export const config = {
  matcher: ['/((?!api|_next/static|_next/image|.*\\.(?:png|svg|ico)$).*)'],
};
