// AGORA-1569: a date that does not exist is refused, not moved to another
// day; and a zone's rule may name a time before midnight or after 24 h.
$ `stdlib/std/time.nu`

@ iso s text → v {
    ( nurl_print text )
    ?? ( time_parse_iso text ) { T t → { ( nurl_print ` ` ) ( nurl_println_int t ) } F _ → { ( nurl_println ` refused` ) } }
}

@ zone s rule i at → v {
    ( nurl_print rule )
    ?? ( tz_parse rule ) { T z → { ( nurl_print ` ` ) ( nurl_println_int ( tz_offset_at z at ) ) } F _ → { ( nurl_println ` refused` ) } }
}

@ main → i {
    ( iso `2024-02-29T00:00:00Z` )
    ( iso `2023-02-29T00:00:00Z` )
    ( iso `2024-04-31T00:00:00Z` )
    ( iso `2024-00-10T00:00:00Z` )
    ( iso `2024-13-01T00:00:00Z` )
    ( iso `2024-01-00T00:00:00Z` )
    ( iso `2024-01-01T24:00:00Z` )
    ( iso `2024-01-01T23:60:00Z` )
    ( iso `2024-01-01T00:00:00+05:30` )
    ( iso `2024-01-01T00:00:00+25:00` )
    ( iso `2024-01-01T00:00:00+05:60` )
    // Nuuk: the clocks change at 01:00 UTC on a Sunday, 22:00 on Saturday there
    ( zone `<-02>2<-01>,M3.5.0/-1,M10.5.0/0` 1711846799 )
    ( zone `<-02>2<-01>,M3.5.0/-1,M10.5.0/0` 1711846800 )
    ( zone `EET-2EEST,M3.4.4/50,M10.4.4/50` 1711756799 )
    ( zone `EET-2EEST,M3.4.4/50,M10.4.4/50` 1711756800 )
    ( zone `EST5EDT,M3.2.0/,M11.1.0` 0 )
    // a change of January's rule that falls in December
    ( zone `AAA0BBB,M1.1.0/-1,M6.1.0/2` 1672527599 )
    ( zone `AAA0BBB,M1.1.0/-1,M6.1.0/2` 1672527600 )
    ( zone `AAA0BBB,M1.1.0/-1,M6.1.0/2` 1685840399 )
    ( zone `AAA0BBB,M1.1.0/-1,M6.1.0/2` 1685840400 )
    // …and one of December's that falls in January
    ( zone `AAA0BBB,M12.5.0/+167,M6.1.0/2` 1704067200 )
    ( zone `AAA0BBB,M12.5.0/+167,M6.1.0/2` 1704581999 )
    ( zone `AAA0BBB,M12.5.0/+167,M6.1.0/2` 1704582000 )
    ( zone `EST5EDT,M3.2.0/167:59:59,M11.1.0` 0 )
    ( zone `EST5EDT,M3.2.0/168,M11.1.0` 0 )
    ( zone `EST5:60EDT,M3.2.0,M11.1.0` 0 )
    ^ 0
}
