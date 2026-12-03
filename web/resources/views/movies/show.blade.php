@extends('layouts.app')

@section('title', $movie->title)
@section('description', \Illuminate\Support\Str::limit(strip_tags($movie->description ?: 'Watch the trailer and details for '.$movie->title.' on AuraCinema.'), 155))
@section('og_type', 'video.movie')
@if($movie->image)
    @section('og_image', rtrim((string) config('auracinema.site_url'), '/').'/storage/'.$movie->image)
@endif
@push('jsonld')
    <script type="application/ld+json">{!! $movie->json_ld !!}</script>
@endpush

@php
    $toMobileDownloadUrl = function (?string $rawUrl): ?string {
        $url = trim((string) $rawUrl);
        if ($url === '') {
            return null;
        }
        return preg_replace(
            '~(https?://(?:www\.)?(?:streamtape\.[a-z]+|stape\.[a-z]+|strcloud\.[a-z]+))/e/~i',
            '$1/v/',
            $url
        ) ?? $url;
    };

    $toEmbedStreamtapeUrl = function (?string $rawUrl): ?string {
        $url = trim((string) $rawUrl);
        if ($url === '') {
            return null;
        }
        return preg_replace(
            '~(https?://(?:www\.)?(?:streamtape\.[a-z]+|stape\.[a-z]+|strcloud\.[a-z]+))/v/~i',
            '$1/e/',
            $url
        ) ?? $url;
    };

    $isDirectFileUrl = function (?string $rawUrl): bool {
        $path = strtolower((string) parse_url((string) $rawUrl, PHP_URL_PATH));
        return str_ends_with($path, '.mp4')
            || str_ends_with($path, '.mkv')
            || str_ends_with($path, '.webm')
            || str_ends_with($path, '.mov')
            || str_contains(strtolower((string) $rawUrl), '.r2.dev/');
    };

    $safeFileBase = \Illuminate\Support\Str::slug($movie->title) ?: 'auracinema-movie';

    $quickDownloads = [];
    if (filled($movie->download_1080p)) {
        $u = $toMobileDownloadUrl($movie->download_1080p);
        $quickDownloads[] = [
            'label' => '1080p FHD',
            'badge' => 'FHD',
            'url' => $u,
            'direct' => $isDirectFileUrl($u),
            'filename' => $safeFileBase.'-1080p.mp4',
        ];
    }
    if (filled($movie->download_720p)) {
        $u = $toMobileDownloadUrl($movie->download_720p);
        $quickDownloads[] = [
            'label' => '720p HD',
            'badge' => 'HD',
            'url' => $u,
            'direct' => $isDirectFileUrl($u),
            'filename' => $safeFileBase.'-720p.mp4',
        ];
    }
    if (filled($movie->download_480p)) {
        $u = $toMobileDownloadUrl($movie->download_480p);
        $quickDownloads[] = [
            'label' => '480p SD',
            'badge' => 'SD',
            'url' => $u,
            'direct' => $isDirectFileUrl($u),
            'filename' => $safeFileBase.'-480p.mp4',
        ];
    }
    if (filled($movie->stream_url)) {
        $u = $toMobileDownloadUrl($movie->stream_url);
        $alreadyAdded = collect($quickDownloads)->contains(fn ($d) => $d['url'] === $u);
        if (! $alreadyAdded) {
            $quickDownloads[] = [
                'label' => 'Direct MP4',
                'badge' => 'MP4',
                'url' => $u,
                'direct' => $isDirectFileUrl($u),
                'filename' => $safeFileBase.'.mp4',
            ];
        }
    }
    if (empty($quickDownloads) && filled($movie->embed_url)) {
        $u = $toMobileDownloadUrl($movie->embed_url);
        $quickDownloads[] = [
            'label' => 'Download Movie',
            'badge' => 'HD',
            'url' => $u,
            'direct' => $isDirectFileUrl($u),
            'filename' => $safeFileBase.'.mp4',
        ];
    }

    $tgAddedAt = $movie->telegram_added_at ? \Illuminate\Support\Carbon::parse($movie->telegram_added_at) : $movie->created_at;
    $isTgExpired = $tgAddedAt && $tgAddedAt->copy()->addWeeks(2)->isPast();
    $waRequestText = 'Hi AuraCinema, please re-upload "'.$movie->title.'" movie: ';
    $waRequestUrl = 'https://wa.me/'.preg_replace('/\D/', '', (string) config('auracinema.whatsapp_number')).'?text='.rawurlencode($waRequestText);
@endphp

@section('content')
    @include('movies._incomplete_notice', ['movie' => $movie])

    <nav class="mb-5 text-xs text-slate-400" aria-label="Breadcrumb">
        <a href="{{ route('home') }}" class="hover:text-white">Home</a> <span class="mx-1">/</span>
        <span class="text-slate-200">{{ $movie->title }}</span>
    </nav>

    @php
        // Turns the free-text description into: aligned detail rows, an optional cast line and a clean story.
        $descLines = preg_split('/\R/u', (string) $movie->description) ?: [];
        $detailRows = [];
        $castLabel = null;
        $castNames = [];
        $storyParas = [];
        $para = [];
        $flushPara = function () use (&$para, &$storyParas) {
            if ($para) { $storyParas[] = implode("\n", $para); $para = []; }
        };
        $isSymbolStart = fn (string $l) => preg_match('/^[^\p{L}\p{N}\s\-\(\"\'\[]{1,4}\s*\S/u', $l) === 1;
        foreach ($descLines as $i => $raw) {
            $line = trim($raw);
            if ($line === '') { $flushPara(); continue; }
            if ($isSymbolStart($line) && preg_match('/^(\X)\s*([^:\x{FF1A}]{1,45}?)\s*[:\x{FF1A}]\s*(.+)$/u', $line, $m)) {
                $flushPara();
                $detailRows[] = ['icon' => $m[1], 'label' => trim($m[2]), 'value' => trim($m[3])];
                continue;
            }
            if ($isSymbolStart($line) && ! str_contains($line, ':')) {
                $flushPara();
                $next = trim((string) ($descLines[$i + 1] ?? ''));
                if (str_starts_with($next, '-')) { $castLabel = trim(preg_replace('/^\X\s*/u', '', $line, 1)); continue; }
                continue;
            }
            if (str_starts_with($line, '-') && $castLabel !== null && ! $para && ! $storyParas) {
                $castNames[] = trim(ltrim($line, "- \t"));
                continue;
            }
            $para[] = $line;
        }
        $flushPara();
        $hasDetailPanel = $detailRows || $castNames;
    @endphp

    <div data-reveal data-spotlight class="relative isolate mb-10 max-w-5xl overflow-hidden rounded-3xl border border-white/10 bg-white/[0.04] shadow-xl shadow-black/30">
        {{-- Banner: a blurred copy of the poster + Ad-Free Browser Notice --}}
        <div class="relative min-h-[12rem] overflow-hidden sm:h-40 sm:min-h-0">
            @if($movie->image)
                <img src="{{ $movie->poster_url }}" alt="" aria-hidden="true" width="48" height="72" loading="lazy" decoding="async"
                     class="pointer-events-none absolute inset-0 h-full w-full scale-150 object-cover opacity-50 blur-2xl">
            @endif
            <div class="pointer-events-none absolute inset-0 bg-gradient-to-t from-zinc-950/90 via-zinc-950/35 to-transparent"></div>

            {{-- Prominent Sinhala Ad-Free Browser Notice + Smart Download Button --}}
            <div class="relative z-10 flex h-full items-start justify-center px-4 pb-24 pt-4 sm:items-center sm:justify-start sm:pb-4 sm:pl-48 sm:pr-6">
                <div class="flex w-full max-w-3xl flex-col gap-3 rounded-2xl border border-orange-400/25 bg-black/45 px-4 py-3 text-left shadow-lg shadow-black/30 backdrop-blur-md sm:flex-row sm:items-center sm:justify-between sm:px-5 sm:py-3.5">
                    <div class="flex min-w-0 items-center gap-3.5">
                        <div class="grid h-10 w-10 shrink-0 place-items-center rounded-xl bg-gradient-to-br from-orange-500/25 to-amber-500/15 text-lg text-orange-400 ring-1 ring-orange-400/35 sm:h-11 sm:w-11 sm:text-xl">
                            <i class="fa-solid fa-shield-halved"></i>
                        </div>
                        <div class="min-w-0">
                            <p class="text-sm font-extrabold leading-snug tracking-tight text-white sm:text-base md:text-lg">
                                Ads නැතුව බලන්න <span class="text-orange-400">Brave Browser</span> හෝ <span class="text-amber-300">AdBlock Browser</span> එකක් භාවිතා කරන්න
                            </p>
                            <p class="mt-0.5 text-[11px] font-medium text-slate-300/90 sm:text-xs">
                                කිසිදු Ad බාධාවකින් තොරව පහසුවෙන් චිත්‍රපට නැරඹීම සඳහා නිර්දේශිතයි.
                            </p>
                        </div>
                    </div>

                    <a id="auraBannerBraveDl"
                       href="https://brave.com/download/"
                       target="_blank"
                       rel="noopener noreferrer"
                       class="inline-flex shrink-0 items-center justify-center gap-1.5 rounded-full bg-gradient-to-r from-orange-500 to-amber-500 px-3.5 py-2 text-xs font-extrabold text-white shadow-md shadow-orange-500/25 transition hover:from-orange-400 hover:to-amber-400">
                        <i class="fa-solid fa-download text-[11px]"></i>
                        <span>Get Brave</span>
                    </a>
                </div>
            </div>
        </div>

        {{-- Poster overlapping the banner, title and chips next to it --}}
        <div class="relative -mt-16 flex flex-col items-center gap-4 px-5 text-center sm:-mt-20 sm:flex-row sm:items-end sm:gap-5 sm:px-6 sm:text-left">
            <div data-tilt="9" data-spotlight class="aspect-[2/3] w-28 shrink-0 overflow-hidden rounded-xl bg-zinc-900 shadow-2xl shadow-black/60 ring-2 ring-white/20 sm:w-36">
                @if($movie->image)
                    <img src="{{ $movie->poster_url }}" alt="{{ $movie->title }}" width="480" height="720" fetchpriority="high" decoding="async" class="h-full w-full object-cover">
                @else
                    <div class="flex h-full w-full items-center justify-center px-3 text-center text-sm text-slate-500">No poster</div>
                @endif
            </div>

            <div class="min-w-0 flex-1 pb-1">
                <h1 class="mb-2 text-2xl font-extrabold tracking-tight sm:text-3xl">{{ $movie->title }}</h1>
                <p class="flex flex-wrap items-center justify-center gap-1.5 text-xs sm:justify-start">
                    @if(request()->cookie('aura_admin') && $movie->is_hidden)
                        <span class="rounded-full bg-amber-500 px-3 py-1 text-xs font-extrabold uppercase tracking-wide text-black">
                            <i class="fa-solid fa-eye-slash"></i> Hidden
                        </span>
                    @endif
                    <a href="{{ route('movies.index', ['type' => $movie->type]) }}" class="chip">{{ $movie->type_label }}</a>
                    @if($movie->genre)
                        <a href="{{ route('movies.index', ['genre' => $movie->genre]) }}" class="chip">{{ $movie->genre }}</a>
                    @endif
                    @if($movie->language)
                        <a href="{{ route('movies.index', ['language' => $movie->language]) }}" class="chip">{{ $movie->language }}</a>
                    @endif
                    @if($movie->year)
                        <a href="{{ route('movies.index', ['year' => $movie->year]) }}" class="chip">{{ $movie->year }}</a>
                    @endif

                    @php
                        $cleanTags = array_filter(array_map('trim', explode(',', (string) $movie->tags)));
                    @endphp
                    @foreach($cleanTags as $tag)
                        <a href="{{ route('movies.index', ['tag' => mb_strtolower($tag)]) }}" class="chip-tag">#{{ $tag }}</a>
                    @endforeach

                    @if($movie->episodes->isNotEmpty())
                        <span class="rounded-full bg-gradient-to-r from-orange-500 to-orange-600 px-3 py-1 text-xs font-bold text-white">{{ $movie->episodes->count() }} EPS</span>
                    @endif
                </p>
                <p class="mt-2 text-[11px] text-slate-500">Added {{ $movie->created_at->format('d M Y') }}</p>
            </div>
        </div>

        {{-- Story + buttons on the left, aligned details on the right --}}
        <div class="grid gap-6 p-5 sm:p-6 {{ $hasDetailPanel ? 'md:grid-cols-[minmax(0,1fr)_20rem]' : '' }}">
            <div class="min-w-0">
                <div class="mb-5 max-w-2xl space-y-3 text-[13px] leading-6 text-slate-300">
                    @forelse($storyParas as $storyPara)
                        <p class="whitespace-pre-line">{{ $storyPara }}</p>
                    @empty
                        <p>No synopsis provided.</p>
                    @endforelse
                </div>

                <div class="flex flex-wrap items-start gap-2.5">
                    @if(!empty($quickDownloads))
                        @php
                            $primaryDl = $quickDownloads[0];
                        @endphp
                        <a href="{{ $primaryDl['url'] }}"
                           data-dl-notice
                           @if($primaryDl['direct']) data-dl-filename="{{ $primaryDl['filename'] }}" @endif
                           target="_blank"
                           rel="noopener noreferrer"
                           class="btn-download">
                            <i class="fa-solid fa-download"></i> Download ({{ $primaryDl['badge'] }})
                        </a>
                    @elseif($movie->telegram_url)
                        <button type="button"
                                data-tg-download
                                data-tg-title="{{ $movie->title }}"
                                data-tg-target="{{ $isTgExpired ? $waRequestUrl : $movie->telegram_url }}"
                                data-tg-expired="{{ $isTgExpired ? '1' : '0' }}"
                                class="btn-download">
                            <i class="fa-brands fa-telegram"></i> Download
                        </button>
                    @endif

                    @if($movie->trailer_embed_url)
                        <button type="button" data-yt-trailer-open class="btn-ghost !px-4 !py-2 !text-xs" aria-haspopup="dialog">
                            <i class="fa-brands fa-youtube text-rose-500"></i> Trailer
                        </button>
                    @elseif($movie->trailer_url)
                        <button type="button" data-trailer-open class="btn-ghost !px-4 !py-2 !text-xs" aria-haspopup="dialog">
                            <i class="fa-solid fa-video text-orange-400"></i> Trailer
                        </button>
                    @endif

                    {{-- Watchlist / Favorites Toggle (Synced with Mobile App) --}}
                    @if(\Illuminate\Support\Facades\Route::has('user.watchlist.toggle'))
                        @auth
                            @php
                                $inWebWatchlist = class_exists(\App\Models\Watchlist::class)
                                    && \Illuminate\Support\Facades\Schema::hasTable('watchlists')
                                    && \App\Models\Watchlist::where('user_id', auth()->id())->where('movie_id', $movie->id)->exists();
                            @endphp
                            <form method="POST" action="{{ route('user.watchlist.toggle') }}" class="inline-block">
                                @csrf
                                <input type="hidden" name="movie_id" value="{{ $movie->id }}">
                                <input type="hidden" name="title" value="{{ $movie->title }}">
                                <input type="hidden" name="poster_url" value="{{ $movie->poster_url ?? '' }}">
                                <input type="hidden" name="type" value="{{ $movie->type ?? 'movie' }}">
                                <input type="hidden" name="year" value="{{ $movie->year ?? '' }}">
                                <button type="submit"
                                        class="btn-ghost !px-4 !py-2 !text-xs {{ $inWebWatchlist ? '!border-rose-500/50 !bg-rose-500/15 !text-rose-400' : '' }}">
                                    <i class="{{ $inWebWatchlist ? 'fa-solid' : 'fa-regular' }} fa-heart text-rose-400"></i>
                                    <span>{{ $inWebWatchlist ? 'In Watchlist' : 'Add to Watchlist' }}</span>
                                </button>
                            </form>
                        @else
                            @if(\Illuminate\Support\Facades\Route::has('user.auth'))
                                <a href="{{ route('user.auth') }}" class="btn-ghost !px-4 !py-2 !text-xs">
                                    <i class="fa-regular fa-heart text-rose-400"></i>
                                    <span>Add to Watchlist</span>
                                </a>
                            @endif
                        @endauth
                    @endif

                    {{-- Report error: opens WhatsApp with a ready message naming this movie --}}
                    @php
                        $waText = 'Hi AuraCinema, I have an error in "'.$movie->title.'" movie: ';
                        $waReport = 'https://wa.me/'.preg_replace('/\D/', '', (string) config('auracinema.whatsapp_number')).'?text='.rawurlencode($waText);
                    @endphp
                    <a href="{{ $waReport }}" target="_blank" rel="noopener" class="btn-ghost !px-4 !py-2 !text-xs">
                        <i class="fa-brands fa-whatsapp text-emerald-400"></i> Report error
                    </a>

                    {{-- Share: WhatsApp share link and a copy-link button; the link always uses the public https address --}}
                    @php
                        $shareUrl = rtrim((string) config('auracinema.site_url'), '/').request()->getPathInfo();
                        $waShare = 'https://wa.me/?text='.rawurlencode('Watch "'.$movie->title.'" on AuraCinema: '.$shareUrl);
                    @endphp
                    <a href="{{ $waShare }}" target="_blank" rel="noopener" class="btn-ghost !px-4 !py-2 !text-xs">
                        <i class="fa-solid fa-share-nodes text-orange-400"></i> Share
                    </a>
                    <button type="button" data-copy-link="{{ $shareUrl }}" class="btn-ghost !px-4 !py-2 !text-xs">
                        <i class="fa-regular fa-copy text-orange-400"></i> <span data-copy-label>Copy link</span>
                    </button>
                    @if(request()->cookie('aura_admin'))
                        <a href="{{ route('movies.edit', $movie) }}" class="btn-ghost !px-4 !py-2 !text-xs">
                            <i class="fa-solid fa-pen-to-square text-orange-400"></i> Edit
                        </a>
                        <form action="{{ route('movies.toggleHide', $movie) }}" method="POST" class="inline-block">
                            @csrf
                            <button type="submit"
                                    class="btn-ghost !px-4 !py-2 !text-xs {{ $movie->is_hidden ? '!border-emerald-500/40 !bg-emerald-500/15 !text-emerald-300 hover:!bg-emerald-500/25' : '!border-amber-500/40 !bg-amber-500/15 !text-amber-300 hover:!bg-amber-500/25' }}">
                                <i class="fa-solid {{ $movie->is_hidden ? 'fa-eye text-emerald-400' : 'fa-eye-slash text-amber-400' }}"></i>
                                <span>{{ $movie->is_hidden ? 'Unhide' : 'Hide' }}</span>
                            </button>
                        </form>
                    @endif
                </div>
                <p class="mt-3 flex items-center gap-1.5 text-xs leading-snug text-slate-400"><i class="fa-brands fa-whatsapp text-emerald-400"></i> මෙම චිත්‍රපටය පිලිබද ගැටලුවක් තිබේනම් කියන්න.</p>
            </div>

            @if($hasDetailPanel)
                <aside class="h-fit rounded-2xl border border-white/10 bg-black/20 p-3 sm:p-4" aria-label="Details">
                    @foreach($detailRows as $row)
                        <div class="grid grid-cols-[1.5rem_6.5rem_minmax(0,1fr)] items-baseline gap-x-2 py-1.5 {{ ! $loop->first ? 'border-t border-white/5' : '' }}">
                            <span class="text-center text-sm">{{ $row['icon'] }}</span>
                            <span class="text-xs text-slate-400">{{ $row['label'] }}</span>
                            <span class="min-w-0 break-words text-sm font-medium text-slate-100">{{ $row['value'] }}</span>
                        </div>
                    @endforeach
                    @if($castNames)
                        <div class="{{ $detailRows ? 'mt-1 border-t border-white/5 pt-2.5' : '' }}">
                            <p class="mb-1.5 text-xs font-bold uppercase tracking-wide text-orange-400">{{ $castLabel ?: 'Cast' }}</p>
                            <p class="text-sm leading-6 text-slate-200">{{ implode(' · ', $castNames) }}</p>
                        </div>
                    @endif
                </aside>
            @endif
        </div>
    </div>

    @if($movie->gallery_items)
        {{-- Gallery: pictures slide sideways; click one to see it large. --}}
        <section data-reveal data-spotlight class="mb-8 rounded-2xl border border-white/10 bg-white/[0.03] p-5 sm:p-6" id="gallery" data-row data-auto data-auto-always aria-label="{{ $movie->title }} pictures">
            <div class="mb-4 flex items-center justify-between gap-3">
                <h2 class="border-l-4 border-orange-500 pl-3 text-base font-bold uppercase tracking-wide text-orange-400">Gallery</h2>
                <div class="flex gap-2">
                    <button type="button" data-dir="-1" aria-label="Scroll left" class="grid h-8 w-8 place-items-center rounded-full border border-white/10 bg-white/5 text-xs transition hover:border-orange-400/60 hover:bg-orange-500/15"><i class="fa-solid fa-chevron-left"></i></button>
                    <button type="button" data-dir="1" aria-label="Scroll right" class="grid h-8 w-8 place-items-center rounded-full border border-white/10 bg-white/5 text-xs transition hover:border-orange-400/60 hover:bg-orange-500/15"><i class="fa-solid fa-chevron-right"></i></button>
                </div>
            </div>
            <div data-track data-reveal-stagger class="row-track -mx-1 flex snap-x snap-mandatory gap-3 overflow-x-auto px-1 py-1">
                @foreach($movie->gallery_items as $i => $item)
                    <button type="button" data-lightbox-open data-full="{{ $item['url'] }}" aria-label="Open picture {{ $i + 1 }} of {{ count($movie->gallery_items) }}"
                            class="aspect-video w-64 shrink-0 snap-start overflow-hidden rounded-xl bg-zinc-900 ring-1 ring-white/10 transition hover:ring-orange-400/60 sm:w-80">
                        <img src="{{ $item['url'] }}" alt="{{ $movie->title }} picture {{ $i + 1 }}" width="640" height="360" loading="lazy" decoding="async" class="h-full w-full object-cover">
                    </button>
                @endforeach
            </div>
        </section>

        <dialog data-lightbox aria-label="{{ $movie->title }} pictures"
                class="w-[min(96vw,72rem)] overflow-hidden rounded-2xl border border-white/10 bg-black p-0 text-white shadow-2xl shadow-orange-500/10">
            <div class="relative grid place-items-center bg-black">
                <img data-lightbox-img src="" alt="" class="max-h-[85vh] w-full object-contain">
                <button type="button" data-lightbox-close aria-label="Close" class="absolute right-3 top-3 grid h-9 w-9 place-items-center rounded-full bg-black/60 transition hover:bg-orange-500"><i class="fa-solid fa-xmark"></i></button>
                <button type="button" data-lightbox-prev aria-label="Previous picture" class="absolute left-3 top-1/2 grid h-10 w-10 -translate-y-1/2 place-items-center rounded-full bg-black/60 transition hover:bg-orange-500"><i class="fa-solid fa-chevron-left"></i></button>
                <button type="button" data-lightbox-next aria-label="Next picture" class="absolute right-3 top-1/2 grid h-10 w-10 -translate-y-1/2 place-items-center rounded-full bg-black/60 transition hover:bg-orange-500"><i class="fa-solid fa-chevron-right"></i></button>
                <p data-lightbox-count class="absolute bottom-3 left-1/2 -translate-x-1/2 rounded-full bg-black/60 px-3 py-1 text-xs"></p>
            </div>
        </dialog>
    @endif

    @if($movie->cast_list)
        <section data-reveal data-spotlight class="mb-10 rounded-2xl border border-white/10 bg-white/[0.03] p-5 sm:p-6" id="cast" data-row aria-label="{{ $movie->title }} cast">
            <div class="mb-4 flex items-center justify-between gap-3">
                <h2 class="border-l-4 border-orange-500 pl-3 text-base font-bold uppercase tracking-wide text-orange-400">Cast</h2>
                <div class="flex gap-2">
                    <button type="button" data-dir="-1" aria-label="Scroll left" class="grid h-8 w-8 place-items-center rounded-full border border-white/10 bg-white/5 text-xs transition hover:border-orange-400/60 hover:bg-orange-500/15"><i class="fa-solid fa-chevron-left"></i></button>
                    <button type="button" data-dir="1" aria-label="Scroll right" class="grid h-8 w-8 place-items-center rounded-full border border-white/10 bg-white/5 text-xs transition hover:border-orange-400/60 hover:bg-orange-500/15"><i class="fa-solid fa-chevron-right"></i></button>
                </div>
            </div>
            <div data-track data-reveal-stagger class="row-track -mx-1 flex snap-x gap-4 overflow-x-auto px-1 py-1">
                @foreach($movie->cast_list as $member)
                    <figure class="w-28 shrink-0 snap-start text-center sm:w-32">
                        <div class="mb-2 aspect-[3/4] overflow-hidden rounded-xl bg-zinc-900 ring-1 ring-white/10">
                            @if($member['photo'])
                                <img src="{{ $member['photo'] }}" alt="{{ $member['name'] }}" width="240" height="320" loading="lazy" decoding="async" class="h-full w-full object-cover">
                            @else
                                <div class="grid h-full w-full place-items-center bg-gradient-to-br from-orange-500/20 to-zinc-900 text-3xl font-extrabold text-orange-300" aria-hidden="true">{{ mb_strtoupper(mb_substr($member['name'], 0, 1)) }}</div>
                            @endif
                        </div>
                        <figcaption>
                            <span class="block text-sm font-semibold leading-tight text-white">{{ $member['name'] }}</span>
                            @if($member['role'])
                                <span class="mt-0.5 block text-xs leading-tight text-slate-400">{{ $member['role'] }}</span>
                            @endif
                        </figcaption>
                    </figure>
                @endforeach
            </div>
        </section>
    @endif

    @if($movie->episodes->isNotEmpty())
        <section data-reveal class="mb-10" id="episodes">
            <h2 class="mb-3 border-l-4 border-orange-500 pl-3 text-base font-bold uppercase tracking-wide text-orange-400">Episodes</h2>
            <div data-reveal-stagger class="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-5 gap-3">
                @foreach($movie->episodes as $episode)
                    @php
                        $epEmbedRaw = \App\Support\EmbedUrl::normalize($episode->url) ?: $episode->url;
                        $epEmbed = $toEmbedStreamtapeUrl($epEmbedRaw);
                        $epRawDl = filled($episode->download_url) ? $episode->download_url : $episode->url;
                        $epDlUrl = $toMobileDownloadUrl($epRawDl);
                        $epIsDirect = $isDirectFileUrl($epDlUrl);
                    @endphp
                    <div class="flex flex-col rounded-md bg-white/5 p-2 ring-1 ring-white/10">
                        {{-- 1. Watch Button --}}
                        <button type="button"
                                data-episode-btn
                                data-episode="{{ $episode->number }}"
                                data-embed-src="{{ $epEmbed }}"
                                data-embed-title="{{ $movie->title }} - Episode {{ $episode->number }}"
                                aria-label="Watch episode {{ $episode->number }}"
                                class="flex w-full items-center justify-center gap-1.5 rounded bg-black/40 py-2.5 text-sm font-semibold text-slate-200 transition hover:bg-orange-500 hover:text-white">
                            <i class="fa-solid fa-play text-xs text-orange-400"></i> Ep {{ $episode->number }}
                        </button>

                        {{-- 2. Direct Download Button --}}
                        @if(!empty($epDlUrl))
                            <a href="{{ $epDlUrl }}"
                               data-dl-notice
                               @if($epIsDirect) data-dl-filename="{{ $safeFileBase }}-ep-{{ $episode->number }}.mp4" @endif
                               target="_blank"
                               rel="noopener noreferrer"
                               class="mt-2 flex w-full items-center justify-center gap-1.5 rounded bg-blue-600/20 py-1.5 text-xs font-medium text-blue-400 transition hover:bg-blue-600 hover:text-white">
                                <i class="fa-solid fa-download"></i> Download
                            </a>
                        @endif

                        {{-- 3. Telegram Download Button --}}
                        @if(!empty($episode->telegram_url))
                            @php
                                $epAddedAt = $episode->created_at ?? $movie->created_at;
                                $isEpTgExpired = $epAddedAt && $epAddedAt->copy()->addWeeks(2)->isPast();
                                $epWaText = 'Hi AuraCinema, please re-upload "'.$movie->title.' - Episode '.$episode->number.'": ';
                                $epWaUrl = 'https://wa.me/'.preg_replace('/\D/', '', (string) config('auracinema.whatsapp_number')).'?text='.rawurlencode($epWaText);
                            @endphp
                            <button type="button"
                                    data-tg-download
                                    data-tg-title="{{ $movie->title }} - Ep {{ $episode->number }}"
                                    data-tg-target="{{ $isEpTgExpired ? $epWaUrl : $episode->telegram_url }}"
                                    data-tg-expired="{{ $isEpTgExpired ? '1' : '0' }}"
                                    class="mt-1.5 flex w-full items-center justify-center gap-1.5 rounded bg-sky-500/20 py-1.5 text-xs font-medium text-sky-400 transition hover:bg-sky-500 hover:text-white">
                                <i class="fa-brands fa-telegram"></i> Telegram
                            </button>
                        @endif
                    </div>
                @endforeach
            </div>
        </section>
    @endif

    @if($movie->trailer_embed_url)
        {{-- YouTube Trailer Pop-up --}}
        <dialog data-yt-trailer-dialog aria-label="{{ $movie->title }} trailer"
                class="fixed inset-0 m-auto w-[min(94vw,60rem)] overflow-hidden rounded-2xl border border-white/10 bg-black p-0 text-white shadow-2xl shadow-orange-500/10 backdrop:bg-black/80 backdrop:backdrop-blur-sm">
            <div class="flex items-center justify-between gap-3 border-b border-white/10 bg-zinc-950 px-4 py-3">
                <p class="flex min-w-0 items-center gap-2 text-sm font-bold"><i class="fa-brands fa-youtube text-rose-500"></i><span class="truncate">{{ $movie->title }} &middot; Trailer</span></p>
                <button type="button" data-yt-trailer-close class="grid h-8 w-8 shrink-0 place-items-center rounded-full bg-white/10 transition hover:bg-orange-500" aria-label="Close trailer"><i class="fa-solid fa-xmark"></i></button>
            </div>
            <div class="aspect-video w-full bg-black">
                <iframe data-yt-trailer-frame
                        data-src="{{ $movie->trailer_embed_url }}?autoplay=1&rel=0"
                        src=""
                        title="{{ $movie->title }} Trailer"
                        class="h-full w-full"
                        allow="accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share"
                        allowfullscreen></iframe>
            </div>
        </dialog>

        <script>
            document.addEventListener('DOMContentLoaded', () => {
                const openBtn = document.querySelector('[data-yt-trailer-open]');
                const dialog = document.querySelector('[data-yt-trailer-dialog]');
                const closeBtn = document.querySelector('[data-yt-trailer-close]');
                const iframe = document.querySelector('[data-yt-trailer-frame]');

                if (!openBtn || !dialog || !iframe) return;

                openBtn.addEventListener('click', () => {
                    iframe.src = iframe.dataset.src;
                    if (typeof dialog.showModal === 'function') {
                        dialog.showModal();
                    } else {
                        dialog.setAttribute('open', '');
                    }
                });

                const closeTrailer = () => {
                    iframe.src = '';
                    if (typeof dialog.close === 'function') {
                        dialog.close();
                    } else {
                        dialog.removeAttribute('open');
                    }
                };

                closeBtn?.addEventListener('click', closeTrailer);
                dialog.addEventListener('close', () => { iframe.src = ''; });
                dialog.addEventListener('click', (e) => {
                    if (e.target === dialog) closeTrailer();
                });
            });
        </script>
    @elseif($movie->trailer_url)
        {{-- Legacy Uploaded MP4 Trailer Pop-up --}}
        <dialog data-trailer-dialog aria-label="{{ $movie->title }} trailer"
                class="w-[min(94vw,60rem)] overflow-hidden rounded-2xl border border-white/10 bg-black p-0 text-white shadow-2xl shadow-orange-500/10">
            <div class="flex items-center justify-between gap-3 border-b border-white/10 bg-zinc-950 px-4 py-3">
                <p class="flex min-w-0 items-center gap-2 text-sm font-bold"><i class="fa-solid fa-video text-orange-400"></i><span class="truncate">{{ $movie->title }} &middot; Trailer</span></p>
                <button type="button" data-trailer-close class="grid h-8 w-8 shrink-0 place-items-center rounded-full bg-white/10 transition hover:bg-orange-500" aria-label="Close trailer"><i class="fa-solid fa-xmark"></i></button>
            </div>
            <video data-trailer-video data-src="{{ $movie->trailer_file_url }}" preload="none" playsinline controls
                   @if($movie->image) poster="{{ $movie->poster_url }}" @endif
                   class="aspect-video max-h-[75vh] w-full bg-black object-contain"></video>
        </dialog>
    @endif

    @php
        $firstEpisode = $movie->episodes->first();
        $rawDefaultSrc = $movie->embed_url ?: ($firstEpisode ? (\App\Support\EmbedUrl::normalize($firstEpisode->url) ?: $firstEpisode->url) : null);
        $defaultPlayerSrc = $toEmbedStreamtapeUrl($rawDefaultSrc);
    @endphp

    @if($defaultPlayerSrc)
        <section data-reveal class="mt-10" id="watch">
            <style>
                /* Player loading screen: a glowing film-reel ring around a play button, over a blurred copy of the poster. */
                @keyframes auraRingSpin { to { transform: rotate(360deg); } }
                @keyframes auraPlayPulse {
                    0%, 100% { transform: scale(1); }
                    50% { transform: scale(1.07); }
                }
                @keyframes auraProgressSlide {
                    0% { transform: translateX(-100%); }
                    100% { transform: translateX(300%); }
                }
                @keyframes auraGlowBreath {
                    0%, 100% { opacity: 0.55; transform: scale(1); }
                    50% { opacity: 0.95; transform: scale(1.12); }
                }
                .aura-ring { position: relative; width: 5.5rem; height: 5.5rem; border-radius: 9999px; }
                .aura-ring::before {
                    content: '';
                    position: absolute; inset: 0; border-radius: inherit;
                    border: 3px solid transparent;
                    border-top-color: var(--color-orange-400);
                    border-right-color: rgba(255, 255, 255, 0.75);
                    animation: auraRingSpin 1.1s linear infinite;
                    will-change: transform;
                }
                .aura-ring-dash {
                    position: absolute; inset: -0.7rem; border-radius: 9999px;
                    border: 2px dashed rgba(255, 255, 255, 0.16);
                }
                .aura-ring-core {
                    position: absolute; inset: 0.55rem; border-radius: 9999px; display: grid; place-items: center;
                    background: radial-gradient(circle at 30% 25%, rgba(255, 255, 255, 0.16), rgba(255, 255, 255, 0.04));
                    border: 1px solid rgba(255, 255, 255, 0.16);
                    box-shadow: 0 0 26px -4px color-mix(in srgb, var(--color-orange-500) 85%, transparent);
                }
                .aura-progress-bar { animation: auraProgressSlide 1.3s cubic-bezier(0.4, 0, 0.2, 1) infinite; will-change: transform; }
                /* The loader sits on top of a playing video: keep it cheap to paint (no blur, no live shadows). */
                #auraPlayerLoader { contain: layout paint; }

                @media (prefers-reduced-motion: reduce) {
                    .aura-ring::before, .aura-progress-bar {
                        animation: none !important;
                    }
                }
            </style>

            <div class="mx-auto mb-3 w-full max-w-4xl">
                <div class="flex flex-wrap items-center justify-between gap-2">
                    <h2 class="text-base font-bold" id="watch-title">Watch now</h2>
                    <div class="flex flex-wrap items-center gap-2">
                        <button type="button" data-fullscreen-btn
                                class="inline-flex items-center gap-1.5 rounded-full border border-white/15 bg-white/5 px-3 py-1 text-xs font-semibold text-slate-200 transition hover:bg-white/15 hover:text-white"
                                aria-label="Open the player in fullscreen">
                            <i class="fa-solid fa-expand"></i> Fullscreen
                        </button>
                        @if(request()->cookie('aura_admin'))
                            {{-- TEST (admin only): sandboxes the player so it cannot open popups or redirect the page. --}}
                            <button type="button" id="auraAdShieldBtn" onclick="toggleAuraAdShield()"
                                    title="Test: blocks popup and redirect ads from the player. If the video will not play, switch it off."
                                    class="inline-flex items-center gap-1.5 rounded-full border border-amber-400/40 bg-amber-500/15 px-3 py-1 text-xs font-semibold text-amber-300 transition hover:brightness-125">
                                <i class="fa-solid fa-shield-halved"></i> <span id="auraAdShieldText">Ad Shield: OFF</span>
                            </button>
                        @endif
                        <button type="button" data-sub-guide-open
                                class="inline-flex items-center gap-1.5 rounded-full border border-orange-500/30 bg-orange-500/10 px-3 py-1 text-xs font-semibold text-orange-300 transition hover:bg-orange-500 hover:text-white">
                            <i class="fa-solid fa-closed-captioning"></i> Subtitle දාගන්න හැටි
                        </button>
                    </div>
                </div>
                <p class="mt-1.5 text-xs font-semibold leading-relaxed text-emerald-400 sm:text-sm">
                    සිදුවන අපහසුතාවයට කනගාටුයි, ads ටිකක් යනවා close කරලා බලන්න.
                </p>
            </div>

            {{-- Player Box with Cute Animated Loading Overlay --}}
            <div id="auraPlayerShell" class="relative mx-auto w-full max-w-4xl overflow-hidden rounded-2xl bg-black ring-1 ring-white/10">
                <div data-embed class="aspect-video w-full bg-black">
                    <button type="button" data-embed-load data-embed-src="{{ $defaultPlayerSrc }}" data-embed-title="{{ $movie->title }}"
                            class="grid aspect-video w-full place-items-center bg-black transition hover:bg-white/[0.02]"
                            aria-label="Load the player for {{ $movie->title }}">
                        <span class="flex items-center gap-2 rounded-full bg-orange-500 px-7 py-3 text-sm font-bold text-white shadow-lg shadow-orange-500/30 transition hover:scale-105">
                            <i class="fa-solid fa-play"></i> Watch now
                        </span>
                    </button>
                </div>

                {{-- Player loading screen (shown on Watch now and when the player's Play button is clicked) --}}
                <div id="auraPlayerLoader"
                     aria-hidden="true"
                     class="on-dark pointer-events-none absolute inset-0 z-20 hidden flex-col items-center justify-center overflow-hidden bg-[#07060f]/95 px-4 text-center transition-opacity duration-300">
                    @if($movie->image)
                        <img src="{{ $movie->poster_url }}" alt="" aria-hidden="true" width="48" height="72" loading="lazy" decoding="async"
                             class="absolute inset-0 h-full w-full object-cover opacity-20">
                    @endif
                    <div class="absolute left-1/2 top-1/2 h-64 w-64 -translate-x-1/2 -translate-y-1/2 rounded-full" style="background: radial-gradient(circle, rgba(249,115,22,.28), transparent 70%)"></div>
                    <div class="absolute inset-0 bg-gradient-to-t from-black/70 via-transparent to-black/50"></div>

                    <div class="relative z-10 flex flex-col items-center">
                        <div class="aura-ring sm:scale-110">
                            <span class="aura-ring-dash"></span>
                            <span class="aura-ring-core"><i class="fa-solid fa-play ml-0.5 text-xl text-white"></i></span>
                        </div>

                        <p class="mt-7 text-[10px] font-extrabold uppercase tracking-[0.32em] text-orange-300">Now loading</p>
                        <p id="auraPlayerFunMsg" class="mt-1.5 min-h-[1.5rem] text-sm font-bold tracking-wide text-white sm:text-base">
                            🍿 Popcorn ලෑස්ති කරගන්න...
                        </p>
                        <p id="auraPlayerLoaderTitle" class="mt-1 max-w-xs truncate text-xs font-medium text-slate-400">
                            {{ $movie->title }}
                        </p>

                        <div class="mt-4 h-1 w-48 overflow-hidden rounded-full bg-white/10">
                            <div class="aura-progress-bar h-full w-1/3 rounded-full bg-gradient-to-r from-orange-400 via-fuchsia-400 to-amber-300 shadow-[0_0_12px_var(--color-orange-400)]"></div>
                        </div>
                    </div>
                </div>
            </div>
        </section>
    @endif


    @php
        $episodeSubs = $movie->episodes->filter(fn ($e) => filled($e->subtitle_url));
        $hasDownloadsBox = !empty($quickDownloads) || filled($movie->telegram_url);
        $hasSubtitlesBox = filled($movie->subtitle_url) || $episodeSubs->isNotEmpty();
        $hasBothBoxes = $hasDownloadsBox && $hasSubtitlesBox;
    @endphp

    {{-- Download & Subtitles Section --}}
    @if($hasDownloadsBox || $hasSubtitlesBox)
        <section data-reveal class="mt-10" id="downloads">
            <div class="{{ $hasBothBoxes ? 'mx-auto grid w-full max-w-5xl grid-cols-1 gap-6 md:grid-cols-2' : 'mx-auto w-full max-w-xl' }}">

                {{-- 1. Select Quality Box --}}
                @if($hasDownloadsBox)
                    <div data-reveal data-spotlight class="rounded-xl border border-white/10 bg-white/5 p-5 shadow-lg">
                        <h3 class="mb-5 flex items-center gap-2 text-sm font-bold uppercase tracking-wider text-slate-200">
                            <i class="fa-solid fa-hard-drive text-orange-500"></i> Select Quality &amp; Download
                        </h3>

                        <div data-reveal-stagger class="space-y-3">
                            @foreach($quickDownloads as $dl)
                                @php
                                    $dlBadge = strtoupper((string) $dl['badge']);
                                    $dlTier = match (true) {
                                        str_contains($dlBadge, '2160') || str_contains($dlBadge, '4K') => '4k',
                                        str_contains($dlBadge, '1080') => 'fhd',
                                        str_contains($dlBadge, '720') => 'hd',
                                        default => 'sd',
                                    };
                                    $dlTierLabel = ['4k' => '4K', 'fhd' => 'FHD', 'hd' => 'HD', 'sd' => 'SD'][$dlTier];
                                @endphp
                                <a href="{{ $dl['url'] }}"
                                   data-dl-notice
                                   @if($dl['direct']) data-dl-filename="{{ $dl['filename'] }}" @endif
                                   target="_blank"
                                   rel="noopener noreferrer"
                                   data-tier="{{ $dlTier }}"
                                   class="dl-row group">
                                    <span class="dl-badge">
                                        <small>{{ $dlTierLabel }}</small>
                                        <b>{{ $dl['badge'] }}</b>
                                    </span>
                                    <span class="min-w-0 flex-1">
                                        <span class="block truncate text-sm font-extrabold text-white">{{ $dl['label'] }}</span>
                                        <span class="mt-1 flex flex-wrap items-center gap-1.5">
                                            <span class="dl-chip">{{ $dl['direct'] ? 'MP4' : 'WEB' }}</span>
                                            <span class="dl-chip dl-chip-ok"><i class="fa-solid fa-bolt"></i> {{ $dl['direct'] ? 'Direct' : 'Link' }}</span>
                                        </span>
                                    </span>
                                    <span class="dl-go"><i class="fa-solid fa-arrow-down"></i><span class="hidden sm:inline">Download</span></span>
                                </a>
                            @endforeach

                            @if($movie->telegram_url)
                                <button type="button"
                                        data-tg-download
                                        data-tg-title="{{ $movie->title }}"
                                        data-tg-target="{{ $isTgExpired ? $waRequestUrl : $movie->telegram_url }}"
                                        data-tg-expired="{{ $isTgExpired ? '1' : '0' }}"
                                        data-tier="tg"
                                        class="dl-row group w-full text-left">
                                    <span class="dl-badge"><i class="fa-brands fa-telegram text-2xl"></i></span>
                                    <span class="min-w-0 flex-1">
                                        <span class="block truncate text-sm font-extrabold text-white">Telegram Download</span>
                                        <span class="mt-1 flex flex-wrap items-center gap-1.5">
                                            <span class="dl-chip">TELEGRAM</span>
                                        </span>
                                    </span>
                                    <span class="dl-go"><i class="fa-solid fa-arrow-down"></i><span class="hidden sm:inline">Download</span></span>
                                </button>
                            @endif
                        </div>

                        @if($movie->watch_with_sub)
                            <div class="mt-4 rounded-xl border border-emerald-500/40 bg-emerald-500/15 p-4 text-center shadow-lg">
                                <p class="text-base font-extrabold leading-relaxed text-emerald-300 sm:text-lg">
                                    <i class="fa-solid fa-closed-captioning mr-1.5"></i>
                                    මේ චිත්‍රපටය සඳහා subtitle අවශ්‍ය නැහැ. Sub දාලා තියෙන්නේ, download කරලා බලන්න.
                                </p>
                            </div>
                        @endif
                    </div>
                @endif

                {{-- 2. Subtitles Box - Only shows if subtitle link is added --}}
                @if($hasSubtitlesBox)
                    <div data-reveal data-reveal-delay="120" data-spotlight class="rounded-xl border border-white/10 bg-white/5 p-5 shadow-lg">
                        <h3 class="mb-5 flex items-center gap-2 text-sm font-bold uppercase tracking-wider text-slate-200">
                            <i class="fa-regular fa-closed-captioning text-orange-500"></i> Subtitles
                        </h3>

                        <div data-reveal-stagger class="space-y-3">
                            @if($movie->subtitle_url)
                                <a href="{{ $movie->subtitle_url }}" download="{{ $safeFileBase }}-sinhala-sub.srt" target="_blank" rel="noopener noreferrer" data-tier="sub" class="dl-row group">
                                    <span class="dl-badge"><i class="fa-regular fa-file-lines text-2xl"></i></span>
                                    <span class="min-w-0 flex-1">
                                        <span class="block truncate text-sm font-extrabold text-white">Sinhala Subtitle</span>
                                        <span class="mt-1 flex flex-wrap items-center gap-1.5">
                                            <span class="dl-chip">SRT</span>
                                            <span class="dl-chip dl-chip-ok">BY AuraCinema</span>
                                        </span>
                                    </span>
                                    <span class="dl-go"><i class="fa-solid fa-arrow-down"></i><span class="hidden sm:inline">Download</span></span>
                                </a>
                            @endif

                            {{-- Per-episode subtitles (series) --}}
                            @if($episodeSubs->isNotEmpty())
                                <div>
                                    <div class="mb-2 text-[10px] font-semibold uppercase text-slate-500">Episode subtitles</div>
                                    <div class="grid grid-cols-3 gap-2 sm:grid-cols-4">
                                        @foreach($episodeSubs as $episode)
                                            <a href="{{ $episode->subtitle_url }}" target="_blank" rel="noopener"
                                               class="dl-ep group">
                                                <i class="fa-solid fa-arrow-down text-[10px]"></i> Ep {{ $episode->number }}
                                            </a>
                                        @endforeach
                                    </div>
                                </div>
                            @endif
                        </div>
                    </div>
                @endif

            </div>
        </section>
    @endif

    {{-- Download Notice Popup Modal ("Ads close කරලා download කරගන්න") --}}
    <dialog data-dl-modal data-autoclose="5000" aria-label="Download notice"
            class="fixed inset-0 m-auto w-[min(92vw,24rem)] overflow-hidden rounded-3xl border border-white/15 bg-zinc-950 p-0 text-white shadow-2xl shadow-black/80 backdrop:bg-black/80 backdrop:backdrop-blur-sm">
        <div class="relative p-6 text-center">
            <div class="absolute inset-x-0 top-0 h-1.5 bg-gradient-to-r from-orange-500 via-amber-400 to-emerald-400"></div>
            <button type="button" data-dl-close aria-label="Close"
                    class="absolute right-3.5 top-3.5 grid h-8 w-8 place-items-center rounded-full bg-white/10 text-white transition hover:bg-orange-500">
                <i class="fa-solid fa-xmark text-sm"></i>
            </button>

            <div class="mx-auto mb-3 mt-1 grid h-14 w-14 place-items-center rounded-2xl bg-orange-500/15 text-2xl text-orange-400 ring-1 ring-orange-500/30">
                <i class="fa-solid fa-download"></i>
            </div>

            <span class="mb-1 inline-block text-[11px] font-bold uppercase tracking-widest text-orange-400">
                AuraCinema Notice
            </span>

            <p class="mb-5 mt-2 text-lg font-extrabold leading-snug text-amber-300">
                Ads close කරලා download කරගන්න
            </p>

            <a href="#" target="_blank" rel="noopener noreferrer" data-dl-ok
               class="block w-full rounded-full bg-orange-500 py-3 text-sm font-extrabold uppercase tracking-wider text-white shadow-lg shadow-orange-500/25 transition hover:bg-orange-400">
                OK &middot; Download
            </a>
        </div>
    </dialog>

    <script>
        document.addEventListener('DOMContentLoaded', () => {
            const dlBtns = document.querySelectorAll('[data-dl-notice]');
            const dlModal = document.querySelector('[data-dl-modal]');
            const dlClose = document.querySelector('[data-dl-close]');
            const dlOk = document.querySelector('[data-dl-ok]');

            if (!dlBtns.length || !dlModal || !dlOk) return;

            dlBtns.forEach((btn) => {
                btn.addEventListener('click', (e) => {
                    e.preventDefault();
                    dlOk.href = btn.href;
                    const fname = btn.dataset.dlFilename;
                    if (fname) {
                        dlOk.setAttribute('download', fname);
                    } else {
                        dlOk.removeAttribute('download');
                    }

                    if (typeof dlModal.showModal === 'function') {
                        dlModal.showModal();
                    } else {
                        dlModal.setAttribute('open', '');
                    }
                });
            });

            const closeDlModal = () => {
                if (typeof dlModal.close === 'function') {
                    dlModal.close();
                } else {
                    dlModal.removeAttribute('open');
                }
            };

            dlClose?.addEventListener('click', closeDlModal);
            dlOk?.addEventListener('click', () => setTimeout(closeDlModal, 150));
            dlModal.addEventListener('click', (e) => {
                if (e.target === dlModal) closeDlModal();
            });
        });
    </script>

    @php
        $hasAnyTelegram = $movie->telegram_url || $movie->episodes->contains(fn ($e) => filled($e->telegram_url));
    @endphp

    @if($hasAnyTelegram)
        <dialog data-tg-modal data-autoclose="5000" aria-label="{{ $movie->title }} Telegram notice"
                class="fixed inset-0 m-auto w-[min(92vw,24rem)] overflow-hidden rounded-3xl border border-white/15 bg-zinc-950 p-0 text-white shadow-2xl shadow-black/80 backdrop:bg-black/80 backdrop:backdrop-blur-sm">
            <div class="relative aspect-[3/4] w-full overflow-hidden bg-zinc-900">
                @if($movie->image)
                    <img src="{{ $movie->poster_url }}" alt="{{ $movie->title }}" class="h-full w-full object-cover">
                @else
                    <div class="flex h-full w-full items-center justify-center bg-gradient-to-br from-sky-900/40 to-zinc-950 text-4xl font-extrabold text-white/20">
                        <i class="fa-brands fa-telegram"></i>
                    </div>
                @endif

                {{-- Top Accent Bar & Close Button --}}
                <div class="absolute inset-x-0 top-0 h-1.5 bg-gradient-to-r from-sky-400 via-cyan-400 to-orange-500"></div>
                <button type="button" data-tg-close aria-label="Close"
                        class="absolute right-3.5 top-4 z-10 grid h-9 w-9 place-items-center rounded-full bg-black/65 text-white ring-1 ring-white/20 backdrop-blur-md transition hover:bg-orange-500">
                    <i class="fa-solid fa-xmark text-sm"></i>
                </button>

                {{-- Bottom Dark Gradient Overlay & Content --}}
                <div class="absolute inset-0 bg-gradient-to-t from-black via-black/85 to-transparent"></div>

                <div class="absolute inset-x-0 bottom-0 flex flex-col items-center p-6 text-center">
                    <span class="mb-1.5 inline-flex items-center gap-1.5 text-[11px] font-bold uppercase tracking-widest text-sky-400">
                        <i class="fa-brands fa-telegram"></i> AuraCinema Notice
                    </span>
                    <h3 data-tg-modal-title class="mb-2 line-clamp-1 text-xl font-extrabold uppercase tracking-tight text-white">
                        {{ $movie->title }}
                    </h3>
                    <p data-tg-msg class="mb-5 text-base font-bold leading-snug text-amber-300 drop-shadow">
                        Copyright ප්‍රශ්න නිසා සති දෙකකින් delete වේ .
                    </p>
                    <a href="#" target="_blank" rel="noopener" data-tg-ok
                       class="w-full rounded-full bg-white py-3 text-sm font-extrabold uppercase tracking-wider text-black shadow-lg transition hover:bg-orange-500 hover:text-white">
                        OK
                    </a>
                </div>
            </div>
        </dialog>

        <script>
            document.addEventListener('DOMContentLoaded', () => {
                const tgBtns = document.querySelectorAll('[data-tg-download]');
                const tgModal = document.querySelector('[data-tg-modal]');
                const tgClose = document.querySelector('[data-tg-close]');
                const tgTitle = document.querySelector('[data-tg-modal-title]');
                const tgMsg = document.querySelector('[data-tg-msg]');
                const tgOk = document.querySelector('[data-tg-ok]');

                if (!tgBtns.length || !tgModal) return;

                tgBtns.forEach((tgBtn) => {
                    tgBtn.addEventListener('click', () => {
                        const isExpired = tgBtn.dataset.tgExpired === '1';
                        tgOk.href = tgBtn.dataset.tgTarget;
                        if (tgTitle && tgBtn.dataset.tgTitle) {
                            tgTitle.textContent = tgBtn.dataset.tgTitle;
                        }
                        tgMsg.textContent = isExpired
                            ? 'Copyright ප්‍රශ්න නිසා delete වී ඇත. කරුනාකර request කරන්න.'
                            : 'Copyright ප්‍රශ්න නිසා සති දෙකකින් delete වේ .';

                        if (typeof tgModal.showModal === 'function') {
                            tgModal.showModal();
                        } else {
                            tgModal.setAttribute('open', '');
                        }
                    });
                });

                const closeModal = () => {
                    if (typeof tgModal.close === 'function') {
                        tgModal.close();
                    } else {
                        tgModal.removeAttribute('open');
                    }
                };

                tgClose?.addEventListener('click', closeModal);
                tgOk?.addEventListener('click', () => setTimeout(closeModal, 150));
                tgModal.addEventListener('click', (e) => {
                    if (e.target === tgModal) closeModal();
                });
            });
        </script>
    @endif

    @if($defaultPlayerSrc)
        {{-- Subtitle Instruction Popup Modal (Zoomed & Clear Step-by-Step Guide) --}}
        <dialog data-sub-guide-modal aria-label="Sinhala Subtitle Guide"
                class="fixed inset-0 m-auto max-h-[92vh] w-[min(94vw,42rem)] overflow-y-auto on-dark rounded-3xl border border-white/15 bg-[#101016] p-0 text-white shadow-2xl shadow-black/95 backdrop:bg-black/85 backdrop:backdrop-blur-md">
            <div class="relative p-5 sm:p-7">
                {{-- Top Gradient Accent --}}
                <div class="absolute inset-x-0 top-0 h-1.5 bg-gradient-to-r from-orange-500 via-amber-400 to-emerald-400"></div>

                {{-- Close Button --}}
                <button type="button" data-sub-guide-close aria-label="Close"
                        class="absolute right-4 top-4 z-10 grid h-9 w-9 place-items-center rounded-full bg-white/10 text-slate-200 ring-1 ring-white/15 transition hover:bg-orange-500 hover:text-white">
                    <i class="fa-solid fa-xmark text-sm"></i>
                </button>

                {{-- Header Section --}}
                <div class="flex items-start gap-3.5 pr-10">
                    <div class="grid h-11 w-11 shrink-0 place-items-center rounded-2xl bg-gradient-to-br from-orange-500/25 to-amber-500/10 text-xl text-orange-400 ring-1 ring-orange-500/40">
                        <i class="fa-solid fa-closed-captioning"></i>
                    </div>
                    <div>
                        <span class="text-[11px] font-bold uppercase tracking-widest text-orange-400">
                            AuraCinema Subtitle Guide
                        </span>
                        <h3 class="mt-0.5 text-lg font-extrabold leading-snug text-white sm:text-xl">
                            සිංහල Subtitle දාගන්නේ කොහොමද?
                        </h3>
                        <p class="mt-1 text-xs font-medium leading-relaxed text-slate-300 sm:text-sm">
                            Video player එකේ පහළ දකුණු කොනේ ඇති <span class="font-bold text-amber-300">Settings (<i class="fa-solid fa-gear text-white"></i>)</span> icon එක ඔබලා <span class="font-bold text-emerald-400">Captions &rarr; Singhalese</span> තෝරන්න.
                        </p>
                    </div>
                </div>

                {{-- Zoomed Step Cards --}}
                <div class="mt-5 grid grid-cols-1 gap-4 sm:grid-cols-2">
                    {{-- Step 1 --}}
                    <div class="flex flex-col overflow-hidden rounded-2xl border border-orange-500/30 bg-zinc-900/90 shadow-lg">
                        <div class="flex items-center gap-2.5 border-b border-white/10 bg-white/[0.03] px-3.5 py-2.5">
                            <span class="grid h-6 w-6 shrink-0 place-items-center rounded-full bg-orange-500 text-xs font-extrabold text-white shadow">
                                1
                            </span>
                            <span class="text-xs font-bold text-slate-100 sm:text-sm">
                                <span class="text-orange-400">Settings (<i class="fa-solid fa-gear"></i>)</span> icon එක ඔබන්න
                            </span>
                        </div>
                        <div class="relative aspect-[16/10] w-full overflow-hidden bg-black">
                            <img src="{{ asset('images/sub-step-1.jpg') }}"
                                 alt="Step 1: Click Settings gear icon"
                                 class="h-full w-full origin-bottom-right scale-[1.75] object-cover">
                        </div>
                    </div>

                    {{-- Step 2 --}}
                    <div class="flex flex-col overflow-hidden rounded-2xl border border-emerald-500/30 bg-zinc-900/90 shadow-lg">
                        <div class="flex items-center gap-2.5 border-b border-white/10 bg-white/[0.03] px-3.5 py-2.5">
                            <span class="grid h-6 w-6 shrink-0 place-items-center rounded-full bg-emerald-500 text-xs font-extrabold text-zinc-950 shadow">
                                2
                            </span>
                            <span class="text-xs font-bold text-slate-100 sm:text-sm">
                                Captions &rarr; <span class="text-emerald-400">Singhalese</span> තෝරන්න
                            </span>
                        </div>
                        <div class="relative aspect-[16/10] w-full overflow-hidden bg-black">
                            <img src="{{ asset('images/sub-step-2.jpg') }}"
                                 alt="Step 2: Select Captions Singhalese"
                                 class="h-full w-full origin-bottom-right scale-[1.75] object-cover">
                        </div>
                    </div>
                </div>

                {{-- Helpful Note --}}
                <div class="mt-4 flex items-center gap-2.5 rounded-xl border border-white/10 bg-white/[0.04] px-3.5 py-2.5 text-xs text-slate-300">
                    <i class="fa-solid fa-circle-info shrink-0 text-amber-400"></i>
                    <span>Full-screen කරලා බලද්දීත් මේ විදිහටම <strong>Settings (<i class="fa-solid fa-gear"></i>)</strong> icon එකෙන් සිංහල subtitle දාගන්න පුළුවන්.</span>
                </div>

                {{-- Action Button --}}
                <button type="button" data-sub-guide-close
                        class="mt-5 flex w-full items-center justify-center gap-2 rounded-full bg-gradient-to-r from-orange-500 to-amber-500 py-3.5 text-sm font-extrabold tracking-wide text-white shadow-lg shadow-orange-500/25 transition hover:from-orange-400 hover:to-amber-400">
                    <i class="fa-solid fa-check"></i> හරි, තේරුණා · දැන් බලමු
                </button>
            </div>
        </dialog>

        <script>
            document.addEventListener('DOMContentLoaded', async () => {
                const dlBtn = document.getElementById('auraBannerBraveDl');
                if (!dlBtn) return;

                try {
                    if (navigator.brave && await navigator.brave.isBrave()) {
                        dlBtn.style.display = 'none';
                        return;
                    }
                } catch (_) {}

                const ua = navigator.userAgent || '';
                if (/Android/i.test(ua)) {
                    dlBtn.href = 'https://play.google.com/store/apps/details?id=com.brave.browser';
                } else if (/iPhone|iPad|iPod/i.test(ua)) {
                    dlBtn.href = 'https://apps.apple.com/app/brave-private-web-browser/id1052879175';
                } else {
                    dlBtn.href = 'https://brave.com/download/';
                }
            });
        </script>

        <script>
            let auraShieldEnabled = false;
            let auraShowLoaderFn = null;
            let auraHideLoaderFn = null;
            let auraPlayClickTriggered = false;
            let auraCurrentEpisodeId = 0;

            function sanitizeStreamtapeEmbedUrl(url) {
                if (!url) return url;
                return url.replace(
                    /(https?:\/\/(?:www\.)?(?:streamtape\.[a-z]+|stape\.[a-z]+|strcloud\.[a-z]+))\/v\//i,
                    '$1/e/'
                );
            }

            function openAuraInBrave() {
                const isAndroid = /Android/i.test(navigator.userAgent);
                const isIOS = /iPhone|iPad|iPod/i.test(navigator.userAgent);
                const epQuery = auraCurrentEpisodeId > 0 ? `&ep=${auraCurrentEpisodeId}` : '';
                const pathWithQuery = `${window.location.pathname}?watch=1${epQuery}`;
                const targetUrl = `${window.location.origin}${pathWithQuery}`;

                if (isAndroid) {
                    const hostAndPath = `${window.location.host}${pathWithQuery}`;
                    const playStoreFallback = encodeURIComponent(
                        'https://play.google.com/store/apps/details?id=com.brave.browser'
                    );
                    window.location.href =
                        `intent://${hostAndPath}#Intent;scheme=https;package=com.brave.browser;S.browser_fallback_url=${playStoreFallback};end`;
                    return;
                }

                if (isIOS) {
                    window.location.href = `brave://open-url?url=${encodeURIComponent(targetUrl)}`;
                }
            }

            async function initBraveAdFreeMode() {
                const braveBtn = document.getElementById('auraOpenBraveBtn');
                const braveBadge = document.getElementById('auraBraveActiveBadge');
                const adNotice = document.getElementById('auraAdNoticeText');
                const isAndroid = /Android/i.test(navigator.userAgent);
                const isIOS = /iPhone|iPad|iPod/i.test(navigator.userAgent);

                let isAlreadyBrave = false;
                try {
                    isAlreadyBrave = Boolean(navigator.brave && await navigator.brave.isBrave());
                } catch (_) {}

                if (isAlreadyBrave) {
                    braveBtn?.classList.add('hidden');
                    braveBadge?.classList.remove('hidden');
                    if (adNotice) {
                        adNotice.textContent = 'Brave Browser Ad-Free Mode සක්‍රියයි. Ads බාධාවකින් තොරව නරඹන්න!';
                    }
                } else if (braveBtn && (isAndroid || isIOS)) {
                    braveBtn.classList.remove('hidden');
                }

                // Brave walin ?watch=1 ekka open wunama player ekata auto-scroll wela load we
                const params = new URLSearchParams(window.location.search);
                if (params.get('watch') === '1') {
                    const epParam = params.get('ep');
                    const watchSection = document.getElementById('watch');
                    watchSection?.scrollIntoView({ behavior: 'smooth', block: 'center' });

                    setTimeout(() => {
                        if (epParam) {
                            const epBtn = document.querySelector(`[data-episode-btn][data-episode="${epParam}"]`);
                            if (epBtn) {
                                epBtn.click();
                                return;
                            }
                        }
                        document.querySelector('[data-embed-load]')?.click();
                    }, 350);
                }
            }

            function applyPlayerAdShield(iframe) {
                if (!iframe) return;

                const rawSrc = iframe.getAttribute('src') || '';
                const cleanSrc = sanitizeStreamtapeEmbedUrl(rawSrc);

                iframe.setAttribute('referrerpolicy', 'no-referrer');

                if (auraShieldEnabled) {
                    const hadSandbox = iframe.hasAttribute('sandbox');
                    if (!hadSandbox) {
                        iframe.setAttribute(
                            'sandbox',
                            'allow-scripts allow-same-origin allow-forms allow-presentation'
                        );
                    }
                    if (cleanSrc && (!hadSandbox || rawSrc !== cleanSrc) && iframe.dataset.shieldReloaded !== cleanSrc) {
                        iframe.dataset.shieldReloaded = cleanSrc;
                        iframe.setAttribute('src', cleanSrc);
                    }
                } else {
                    const hadSandbox = iframe.hasAttribute('sandbox');
                    iframe.removeAttribute('sandbox');
                    delete iframe.dataset.shieldReloaded;
                    if (cleanSrc && (hadSandbox || rawSrc !== cleanSrc)) {
                        iframe.setAttribute('src', cleanSrc);
                    }
                }

                if (cleanSrc && cleanSrc !== 'about:blank' && iframe.dataset.loaderBoundSrc !== cleanSrc) {
                    iframe.dataset.loaderBoundSrc = cleanSrc;
                    auraPlayClickTriggered = false;
                    if (typeof auraShowLoaderFn === 'function') {
                        auraShowLoaderFn(iframe.getAttribute('title') || '', 2600);
                    }
                    if (typeof auraHideLoaderFn === 'function') {
                        iframe.addEventListener('load', auraHideLoaderFn, { once: true });
                    }
                }
            }

            function paintAuraShieldBtn() {
                const btn = document.getElementById('auraAdShieldBtn');
                const label = document.getElementById('auraAdShieldText');

                if (btn && label) {
                    if (auraShieldEnabled) {
                        label.textContent = 'Ad Shield: ON';
                        btn.classList.remove('border-amber-400/40', 'bg-amber-500/15', 'text-amber-300');
                        btn.classList.add('border-sky-400/40', 'bg-sky-500/15', 'text-sky-300');
                    } else {
                        label.textContent = 'Ad Shield: OFF';
                        btn.classList.remove('border-sky-400/40', 'bg-sky-500/15', 'text-sky-300');
                        btn.classList.add('border-amber-400/40', 'bg-amber-500/15', 'text-amber-300');
                    }
                }
            }

            function toggleAuraAdShield() {
                auraShieldEnabled = !auraShieldEnabled;
                try { localStorage.setItem('aura_adshield', auraShieldEnabled ? '1' : '0'); } catch (_) {}
                paintAuraShieldBtn();

                const embedContainer = document.querySelector('[data-embed]');
                if (embedContainer) {
                    embedContainer.querySelectorAll('iframe').forEach((iframe) => {
                        delete iframe.dataset.shieldReloaded;
                        delete iframe.dataset.loaderBoundSrc;
                        applyPlayerAdShield(iframe);
                    });
                }
            }

            document.addEventListener('DOMContentLoaded', () => {
                try { auraShieldEnabled = localStorage.getItem('aura_adshield') === '1'; } catch (_) {}
                paintAuraShieldBtn();

                const embedContainer = document.querySelector('[data-embed]');
                const playerLoader = document.getElementById('auraPlayerLoader');
                const playerLoaderTitle = document.getElementById('auraPlayerLoaderTitle');
                const playerFunMsg = document.getElementById('auraPlayerFunMsg');
                const funCaptions = [
                    '🍿 Popcorn ලෑස්ති කරගන්න...',
                    '🎬 Cinema screen එක සූදානම් වෙමින් පවතී...',
                    '✨ ඔන්න දැන් පටන් ගන්නවා...'
                ];
                let loaderFallbackTimer = null;
                let captionInterval = null;
                const baseTitle = @json($movie->title);
                let currentTitle = baseTitle;

                auraShowLoaderFn = (titleText, durationMs = 4200) => {
                    if (!playerLoader) return;
                    if (playerLoaderTitle) {
                        playerLoaderTitle.textContent = titleText || currentTitle;
                    }

                    let msgIdx = 0;
                    if (playerFunMsg) playerFunMsg.textContent = funCaptions[0];
                    clearInterval(captionInterval);
                    captionInterval = setInterval(() => {
                        msgIdx = (msgIdx + 1) % funCaptions.length;
                        if (playerFunMsg) playerFunMsg.textContent = funCaptions[msgIdx];
                    }, 1300);

                    clearTimeout(loaderFallbackTimer);
                    playerLoader.classList.remove('hidden', 'opacity-0');
                    playerLoader.classList.add('flex', 'opacity-100');

                    loaderFallbackTimer = setTimeout(() => {
                        if (typeof auraHideLoaderFn === 'function') auraHideLoaderFn();
                    }, durationMs);
                };

                auraHideLoaderFn = () => {
                    if (!playerLoader || playerLoader.classList.contains('hidden')) return;
                    clearTimeout(loaderFallbackTimer);
                    clearInterval(captionInterval);
                    playerLoader.classList.remove('opacity-100');
                    playerLoader.classList.add('opacity-0');
                    setTimeout(() => {
                        playerLoader.classList.add('hidden');
                        playerLoader.classList.remove('flex');
                    }, 300);
                };

                // Player eka athule thiyena Play button eka click kalama (00:00 / 00:00 buffer weddi) animation eka pennima
                window.addEventListener('blur', () => {
                    setTimeout(() => {
                        if (!embedContainer || auraPlayClickTriggered) return;
                        const activeEl = document.activeElement;
                        if (activeEl && activeEl.tagName === 'IFRAME' && embedContainer.contains(activeEl)) {
                            auraPlayClickTriggered = true;
                            if (typeof auraShowLoaderFn === 'function') {
                                auraShowLoaderFn(currentTitle, 1500);
                            }
                        }
                    }, 50);
                });

                // 1. [data-embed] athule load wena Streamtape player iframe ekata Ad Shield + Cute Loader bind kirima
                if (embedContainer) {
                    const attachShield = (iframe) => {
                        applyPlayerAdShield(iframe);
                        const attrObserver = new MutationObserver(() => applyPlayerAdShield(iframe));
                        attrObserver.observe(iframe, { attributes: true, attributeFilter: ['src'] });
                    };

                    embedContainer.querySelectorAll('iframe').forEach(attachShield);

                    const embedObserver = new MutationObserver((mutations) => {
                        mutations.forEach((m) => {
                            m.addedNodes.forEach((node) => {
                                if (node.nodeType !== 1) return;
                                if (node.tagName === 'IFRAME') {
                                    attachShield(node);
                                } else if (node.querySelectorAll) {
                                    node.querySelectorAll('iframe').forEach(attachShield);
                                }
                            });
                        });
                    });
                    embedObserver.observe(embedContainer, { childList: true, subtree: true });
                }

                // 2. "Subtitle දාගන්න හැටි" button eka ebuwama witharak guide popup eka open kirima
                const subModal = document.querySelector('[data-sub-guide-modal]');
                const closeBtns = document.querySelectorAll('[data-sub-guide-close]');
                const manualOpenBtn = document.querySelector('[data-sub-guide-open]');

                if (subModal) {
                    const openSubGuide = () => {
                        if (typeof subModal.showModal === 'function') {
                            if (!subModal.open) subModal.showModal();
                        } else {
                            subModal.setAttribute('open', '');
                        }
                    };

                    const closeSubGuide = () => {
                        if (typeof subModal.close === 'function') {
                            subModal.close();
                        } else {
                            subModal.removeAttribute('open');
                        }
                    };

                    manualOpenBtn?.addEventListener('click', openSubGuide);
                    closeBtns.forEach((btn) => btn.addEventListener('click', closeSubGuide));
                    subModal.addEventListener('click', (e) => {
                        if (e.target === subModal) closeSubGuide();
                    });
                }

                // 3. Watch Now, Episodes & Continue Watching Two-Way Sync (Website -> Mobile App)
                let isPlayingStarted = false;
                let watchedSeconds = {{ (int) request()->query('t', 0) }};

                document.querySelector('[data-embed-load]')?.addEventListener('click', (e) => {
                    isPlayingStarted = true;
                    auraPlayClickTriggered = false;
                    currentTitle = e.currentTarget.dataset.embedTitle || baseTitle;
                    if (typeof auraShowLoaderFn === 'function') {
                        auraShowLoaderFn(currentTitle, 2600);
                    }
                });

                document.querySelectorAll('[data-episode-btn]').forEach((btn, idx) => {
                    btn.addEventListener('click', () => {
                        isPlayingStarted = true;
                        auraPlayClickTriggered = false;
                        const epNum = parseInt(btn.dataset.episode || '', 10);
                        auraCurrentEpisodeId = !Number.isNaN(epNum) ? epNum : (idx + 1);
                        currentTitle = btn.dataset.embedTitle || `${baseTitle} - Episode ${auraCurrentEpisodeId}`;
                        watchedSeconds = 0;
                        if (typeof auraShowLoaderFn === 'function') {
                            auraShowLoaderFn(currentTitle, 2600);
                        }
                    });
                });

                // 4. Brave Ad-Free Button & ?watch=1 Auto-Load Initialize kirima
                initBraveAdFreeMode();

                @if(auth()->check() && \Illuminate\Support\Facades\Route::has('user.history.store'))
                const historyEndpoint = "{{ route('user.history.store') }}";
                const csrfToken = "{{ csrf_token() }}";

                setInterval(() => {
                    const activeFrame = embedContainer ? embedContainer.querySelector('iframe[src*="http"]') : null;
                    if (!document.hidden && (isPlayingStarted || activeFrame)) {
                        watchedSeconds += 15;
                        fetch(historyEndpoint, {
                            method: 'POST',
                            headers: {
                                'Content-Type': 'application/json',
                                'Accept': 'application/json',
                                'X-CSRF-TOKEN': csrfToken
                            },
                            body: JSON.stringify({
                                movie_id: {{ (int) $movie->id }},
                                episode_id: auraCurrentEpisodeId,
                                title: currentTitle,
                                poster_url: @json($movie->poster_url ?? ''),
                                type: @json($movie->type ?? 'movie'),
                                position_seconds: watchedSeconds,
                                duration_seconds: 0
                            })
                        }).catch(() => {});
                    }
                }, 15000);
                @endif
            });
        </script>
    @endif
@endsection
