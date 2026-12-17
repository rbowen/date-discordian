#$Header: /cvsroot/date-discordian/lib/Date/Discordian.pm,v 1.36 2003/06/08 01:54:03 rbowen Exp $
package Date::Discordian;
use strict;
use warnings;
use vars qw($VERSION @ISA @EXPORT @EXPORT_OK @SEASONS @DAYS @HOLYDAYS);
require Exporter;
use Carp;

@ISA       = qw(Exporter);
@EXPORT    = qw( discordian inverse_discordian );
@EXPORT_OK = qw( @SEASONS @DAYS );
$VERSION   = '2.00';

@SEASONS = qw(Chaos Discord Confusion Bureaucracy Aftermath);
@DAYS =
  ( 'Sweetmorn', 'Boomtime', 'Pungenday', 'Prickle Prickle', 'Setting Orange' );

@HOLYDAYS = (
    [ 'Mungoday', 'Chaoflux' ],
    [ 'Mojoday',  'Discoflux' ],
    [ 'Syaday',   'Confuflux' ],
    [ 'Zaraday',  'Bureflux' ],
    [ 'Maladay',  'Afflux' ],
);

# Days in each month of a normal year, and the days before each month.
my @MONTH_DAYS = ( 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 );
my @DAYS_BEFORE_MONTH;
{
    my $sum = 0;
    for my $m ( 0 .. 11 ) {
        $DAYS_BEFORE_MONTH[$m] = $sum;
        $sum += $MONTH_DAYS[$m];
    }
}

my %SEASON_NUMBER;
@SEASON_NUMBER{ map { lc } @SEASONS } = ( 0 .. $#SEASONS );

# Calendar arithmetic. Everything below works on the proleptic Gregorian
# calendar and on UTC, with no help from any other module.

sub _isleap {
    my $y = shift;
    return ( $y % 4 == 0 && ( $y % 100 != 0 || $y % 400 == 0 ) ) ? 1 : 0;
}

sub _month_length {
    my ( $y, $m ) = @_;
    return $MONTH_DAYS[ $m - 1 ] + ( $m == 2 && _isleap($y) ? 1 : 0 );
}

# Days since 1970-01-01 for a year, month (1..12) and day.
sub _days_from_civil {
    my ( $y, $m, $d ) = @_;
    $y -= 1 if $m <= 2;
    my $era = int( ( $y >= 0 ? $y : $y - 399 ) / 400 );
    my $yoe = $y - $era * 400;
    my $doy = int( ( 153 * ( $m + ( $m > 2 ? -3 : 9 ) ) + 2 ) / 5 ) + $d - 1;
    my $doe = $yoe * 365 + int( $yoe / 4 ) - int( $yoe / 100 ) + $doy;
    return $era * 146097 + $doe - 719468;
}

# The reverse: year, month and day for a count of days since 1970-01-01.
sub _civil_from_days {
    my $z = shift;
    $z += 719468;
    my $era = int( ( $z >= 0 ? $z : $z - 146096 ) / 146097 );
    my $doe = $z - $era * 146097;
    my $yoe =
      int( ( $doe - int( $doe / 1460 ) + int( $doe / 36524 ) -
          int( $doe / 146096 ) ) / 365 );
    my $y   = $yoe + $era * 400;
    my $doy = $doe - ( 365 * $yoe + int( $yoe / 4 ) - int( $yoe / 100 ) );
    my $mp  = int( ( 5 * $doy + 2 ) / 153 );
    my $d   = $doy - int( ( 153 * $mp + 2 ) / 5 ) + 1;
    my $m   = $mp + ( $mp < 10 ? 3 : -9 );
    $y += 1 if $m <= 2;
    return ( $y, $m, $d );
}

# Dies unless the argument looks like a number of seconds.
sub _check_epoch {
    my $e = shift;
    croak "Not an epoch time: '$e'" unless $e =~ /^-?\d+(?:\.\d+)?$/;
}

# Year, month, day, hour, minute and second for an epoch time, in UTC.
sub _parts_from_epoch {
    my $epoch = shift;

    # Round down to a whole second. In Perl, % on a positive right side
    # is never negative, so this also works before 1970.
    my $e = int($epoch);
    $e -= 1 if $e > $epoch;
    my $secs = $e % 86400;
    my $days = ( $e - $secs ) / 86400;
    my ( $y, $m, $d ) = _civil_from_days($days);
    return ( $y, $m, $d, int( $secs / 3600 ), int( $secs % 3600 / 60 ),
        $secs % 60 );
}

sub _epoch_from_parts {
    my ( $y, $m, $d, $hh, $mm, $ss ) = @_;
    return _days_from_civil( $y, $m, $d ) * 86400 + $hh * 3600 + $mm * 60 + $ss;
}

# Epoch time for a date and time, after checking that they exist.
sub _checked_epoch {
    my ( $y, $m, $d, $hh, $mm, $ss ) = @_;
    croak "Month $m is out of range 1..12" unless $m >= 1 && $m <= 12;
    croak "Day $d is out of range for $y-$m"
      unless $d >= 1 && $d <= _month_length( $y, $m );
    croak "Time $hh:$mm:$ss is out of range"
      unless $hh <= 23 && $mm <= 59 && $ss <= 59;
    return _epoch_from_parts( $y, $m, $d, $hh, $mm, $ss );
}

# sub new  {{{

sub new {    # There is nothing new under the sun.
    my $class = shift;
    my %args  = @_;

    $args{discordian} = delete $args{disco} if defined $args{disco};
    $args{epoch}      = delete $args{EPOCH} if defined $args{EPOCH};

    my $epoch;
    if ( defined $args{discordian} ) {
        $epoch = from_discordian( $args{discordian} );
    } elsif ( defined $args{ical} ) {
        $args{ical} =~ /^(\d{4})(\d\d)(\d\d)(?:T(\d\d)(\d\d)(\d\d))?Z?$/
          or croak "Not an iCalendar date: '$args{ical}'";
        $epoch = _checked_epoch( $1, $2, $3, $4 || 0, $5 || 0, $6 || 0 );
    } elsif ( defined $args{year} ) {
        $epoch = _checked_epoch(
            $args{year},
            $args{month} || 1,
            $args{day}   || 1,
            $args{hour}  || 0,
            $args{min}   || 0,
            $args{sec}   || 0
        );
    } else {
        $epoch = defined $args{epoch} ? $args{epoch} : time;
        _check_epoch($epoch);
    }

    return bless { epoch => $epoch }, $class;
}    #}}}

# Date and time components, in UTC
sub epoch  { return $_[0]->{epoch} }
sub year   { return ( _parts_from_epoch( $_[0]->{epoch} ) )[0] }
sub month  { return ( _parts_from_epoch( $_[0]->{epoch} ) )[1] }
sub day    { return ( _parts_from_epoch( $_[0]->{epoch} ) )[2] }
sub hour   { return ( _parts_from_epoch( $_[0]->{epoch} ) )[3] }
sub minute { return ( _parts_from_epoch( $_[0]->{epoch} ) )[4] }
sub second { return ( _parts_from_epoch( $_[0]->{epoch} ) )[5] }

# The iCalendar form: 20010103Z at midnight, 20010103T120000Z otherwise.
sub ical {
    my ( $y, $m, $d, $hh, $mm, $ss ) = _parts_from_epoch( $_[0]->{epoch} );
    my $date = sprintf( '%04d%02d%02d', $y, $m, $d );
    return "${date}Z" unless $hh || $mm || $ss;
    return sprintf( '%sT%02d%02d%02dZ', $date, $hh, $mm, $ss );
}

# sub discordian {{{

sub discordian {    # Not to be confused with sub genius.
    return _hash_for( $_[0] )->{disco};

    # Fnord!
}    #}}}

# sub to_discordian {{{

sub to_discordian {    # Be careful. It's hard to get back.
    return _hash_for( $_[0] )->{disco};
}    #}}}

# Returns the discohash for an object, or for an epoch time (default now).
sub _hash_for {
    my $d = shift;
    my $epoch;
    if ( ref $d ) {
        $epoch = $d->{epoch};
    } else {
        $epoch = defined $d ? $d : time;
        _check_epoch($epoch);
    }
    my ( $year, $month, $day ) = _parts_from_epoch($epoch);
    return discohash( $year, $month, $day );
}

sub discohash {    # Is that something you smoke at a disco?
    my ( $year, $month, $d ) = @_;

    my ( $season, $day, $dow, $yold, $holyday, $datestring, $tibbs );

    my $yday = $DAYS_BEFORE_MONTH[ $month - 1 ] + $d;
    $yday++ if $month > 2 && _isleap($year);

    if ( _isleap($year) ) {
        if ( $yday <= 59 ) {

            # nothing changes
        } elsif ( $yday == 60 ) {

            # leap day!
            $datestring = "St. Tibb's Day";
            $tibbs      = 1;
        } else {

            # The rest of the year after leap day
            $yday--;
        }
    }    # End leap year stuff

    $season = int( ( $yday - 1 ) / 73 );
    $day  = ( $yday % 73 ) || 73;
    $dow  = $yday % 5;
    $yold = $year + 1166;

    if    ( $day == 5 )  { $holyday = $HOLYDAYS[$season][0]; }
    elsif ( $day == 50 ) { $holyday = $HOLYDAYS[$season][1]; }
    else                 { $holyday = undef; }

    unless ($datestring) {
        if ($holyday) {
            $datestring =
                $DAYS[ $dow - 1 ] . ' (' 
              . $holyday . '), '
              . $SEASONS[$season] . ' '
              . $day;
        } else {
            $datestring =
              $DAYS[ $dow - 1 ] . ', ' . $SEASONS[$season] . ' ' . $day;
        }
    }

    $datestring .= " YOLD $yold";

    my $discohash = {
        disco     => $datestring,
        season    => $SEASONS[$season],
        yold      => $yold,
        holyday   => $holyday,
        seasonday => $day,
        discoday  => $DAYS[ $dow - 1 ],
    };

    # St. Tibb's Day belongs to no season, no week and no holyday.
    if ($tibbs) {
        @$discohash{qw(season seasonday discoday holyday)} = (undef) x 4;
    }

    return $discohash;
}    #}}}

# sub inverse_discordian {{{

sub inverse_discordian {    # Sounds like a wrestling hold.
    if ( ref $_[0] ) {
        my $self = shift;
        return $self->epoch;
    } else {
        return from_discordian( $_[0] );
    }
}    #}}}

# sub from_discordian {{{

sub from_discordian {    # You only think it's possible.
    my $input = shift;
    my $epoch;

    croak "No Discordian date given"
      unless defined $input && $input =~ /\S/;

    my $discordian = $input;
    for ($discordian) {

        # The day does not really matter ...
        s/sweetmorn|boomtime|setting orange|prickle prickle|pungenday//i;
        s/,//g;
        s/YOLD//i;
        s/\s+/ /g;
        s/\(.*?\)//;     # Holydays
        s/^\s+//;
        s/\s+$//;
    }

    # Special case - St. Tibb's Day
    if ( $discordian =~ /^st\.? tibb'?s day\s+(\d+)$/i ) {
        my $yold = $1;
        my $year = $yold - 1166;
        croak "St. Tibb's Day does not exist in YOLD $yold (not a leap year)"
          unless _isleap($year);
        $epoch = _days_from_civil( $year, 2, 29 ) * 86400;
    } else {

        # With any luck, we now have "season day year"
        my ( $season, $day, $year, @extra ) = split / /, $discordian;
        croak "Not a Discordian date: '$input'"
          unless defined $year && !@extra && $day =~ /^\d+$/ && $year =~ /^\d+$/;

        croak "Unknown season '$season' in '$input'"
          unless exists $SEASON_NUMBER{ lc $season };
        croak "Day $day is out of range 1..73 in '$input'"
          unless $day >= 1 && $day <= 73;

        $year -= 1166;
        my $doy = $SEASON_NUMBER{ lc $season } * 73 + $day;
        $doy++ if ( $doy >= 60 && _isleap($year) );
        $epoch = ( _days_from_civil( $year, 1, 1 ) + $doy - 1 ) * 86400;
    }

    return $epoch;
}    #}}}

# sub season {{{

sub season {    # For everything, there is a season.
    return _hash_for( $_[0] )->{season};    # turn, turn, turn
}    #}}}

# sub discoday {{{

sub discoday {    # Stayin' alive
    return _hash_for( $_[0] )->{discoday};
}    # }}}

# sub yold {{{

sub yold {

    # Some folks say the epoch begins in 4000 BC. This is heresy. Spurn
    # these people. Or at least make strange chicken noises at them.

    return _hash_for( $_[0] )->{yold};
}    #}}}

# sub holyday {{{

sub holyday {    # Eat a hot dog
    return _hash_for( $_[0] )->{holyday};
}    #}}}

'Hail Eris!';

# Docs {{{

=head1 NAME

Date::Discordian - Calculate the Discordian date of a particular day

=head1 SYNOPSIS

  use Date::Discordian;
  $discordian = discordian(time);
  $epochtime = inverse_discordian('bureaucracy 47, 3166');

Or, the OO interface ...

  use Date::Discordian;
  my $disco = Date::Discordian->new( epoch => time );
  $discordian = $disco->discordian;

  my $date = Date::Discordian->new( 
    discordian => 'bureaucracy 47, 3166');
  $epoch = $date->epoch;
  $ical = $date->ical;
  $discordian = $date->discordian;

  $season = $date->season;
  $discoday = $date->discoday; # eg 'Pungenday'
  $yold = $date->yold;
  $holyday = $date->holyday;

Or, for dates outside of the epoch:

  my $disco = Date::Discordian->new( ical => '17760704Z' );
  $discordian = $disco->discordian;

A Date::Discordian object also has C<epoch>, C<ical>, C<year>, C<month>,
C<day>, C<hour>, C<minute> and C<second> methods. All times are UTC.

=head1 DESCRIPTION

Calculate the Discordian date of a particular 'real' date.

Date::Discordian exports two functions - discordian(), and
inverse_discordian. C<discordian()>,
when given a time value, returns a string, giving the Discordian
date for the given day. I<inverse_discordian()>, given a
Discordian date in the same format that C<discordian()> emits,
returns an epoch time value. It is pretty picky about time
format. Pity.

I'm really not sure how this would ever be used, so if you actually use
this, send me a note.

=head1 Bugs/To Do

    There are no bugs. Only misinterpretation of the documentation.
    Accept C<ddate>-style input. And possibly output the same format as
        ddate, since that seems more widely accepted
    Perhaps an option of some variety to be able to create dates to use
        the 4000bc epoch rather than the 1166bc epoch
    Get mentioned in more articles about the cool things you can do with
        Perl (http://www.perl.com/pub/a/2001/10/31/lighter.html)

=head1 General comments

When I first started working on this module, it was purely as an
exercise to get started on Date:: modules in general. Since that time, I
have become alarmingly aware of how the events of real life seem to
follow the Discordian calendrical rhythm. Perhaps this is just because
everything sucks all of the time, but it seems to be a little deeper
than this.

You can find out more about the Discordian Calendar at
http://jubal.westnet.com/hyperdiscordia/discordian_calendar.html
and at a plethora of other sites on the Internet.

It is related to the Principia Discordia 
(http://members.xoom.com/ffungo/titlepage.html)
and the "religion" of Discordianism. I suppose that there are people
that actually take this sort of thing seriously. But then, there are
people that collect Beanie Babies, so what do you expect?

=head1 AUTHOR

	Rich Bowen (DrBacchus) <rbowen@rcbowen.com> 
          -- (doubter of the wisdom of Discordianism)
	Matt Cashner <eek@eekeek.org> 
          -- (Sungo the Funky)

=head1 SEE ALSO

DateTime::Calendar::Discordian

http://datetime.perl.org/

datetime@perl.org (http://lists.perl.org/showlist.cgi?name=datetime)

Calendrical Calculations, by Reingold and Dershowitz. Not that it has
anything to do with this calendar, but it is a great resource if you are
interested in algorithmic calendars. And, on that same note, the Oxford
Companion to the Year is a wonderful book too.

=cut

#}}}

