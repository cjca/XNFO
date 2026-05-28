#!/usr/bin/perl

# XNFO v1.5 - Grab Song Information from XM Radio Online.
# Copyright (C) 2005, 2006, Christopher J. Carlson <c@rlson.net>
#
# The author of this software is not affiliated with XM Satellite Radio® or any of
# its subsidiaries in any way or form.  The Mark XM®, alone and in combination
# with other words and design elements, is the registered trademark of
# XM Satellite Radio Inc.  XM Satellite Radio Inc. makes no representation with
# respect to, and assumes no liability for the goods being offered, and any
# statements, representations, and other content appearing herein.
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program; if not, write to the Free Software
# Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA  02110-1301, USA.

use strict;
use XML::Simple;
use Data::Dumper;
use LWP::UserAgent;
use Win32::Console;
use HTTP::Request::Common;

my $DEBUG = 0;
my $arraySize = 5;
my $version = '1.5';

#------------------------------------------------------------------------------#

my %Config = loadConfig("XNFO.cfg");

my $username = $Config{username} ||
   die("Please define Username in XNFO.cfg\n");
my $password = $Config{password} ||
   die("Please define Password in XNFO.cfg\n");
my $login_url = $Config{loginurl} ||
   'http://xmro.xmradio.com/xstream/login_servlet.jsp';
my $data_url = $Config{dataurl} ||
   'http://player.xmradio.com/padData/pad_data_servlet.jsp';
my $undefinedChannel = $Config{undefinedChannel} || 22;

my $authInterval = $Config{authinterval} || 100;
my $songRequestInterval = $Config{songrequestinterval} || 10;

my $fileFormat = $Config{fileformat} || "<ARTIST> - <SONGNAME>"; 

#------------------------------------------------------------------------------#

chomp(my $chanNum = $ARGV[0]);
unless (defined $chanNum) {$chanNum = $undefinedChannel;}

if ($ARGV[1] eq "-debug") { $DEBUG++; }

print "Starting XNFO v$version\n";
print "(DEBUG MODE)\n" if $DEBUG;

if ($songRequestInterval < 3) {
    print "Note: Song Request Interval too short.  Setting to 5 seconds\n";
    $songRequestInterval = 3;
}

my $oldSongName;

my $ua = LWP::UserAgent->new;
$ua->cookie_jar({});

my $CONSOLE = Win32::Console->new();
my $xmlData;
my $data;

#------------------------------------------------------------------------------#

sub loadConfig {
    my $FileName = shift;

    my %Config;
    open (CONFIG, "$FileName") || die "Unable to Locate or Open $FileName\n";
    while (<CONFIG>) {
        chomp; s/#.*//; s/^\s+//; s/\s+$//;
        next unless length;
        my ($var, $value) = split(/\s*=\s*/, $_, 2);
        $Config{lc($var)} = $value;
    }
    return %Config;
}

#------------------------------------------------------------------------------#

sub authUser {
    print "Authenticating User $username... ";
    my $rep = $ua->request(POST $login_url,
    [user_id => $username,
     pword => $password]);

    $data = $ua->request(GET $data_url.'?channel=0');

    if ($data->{_headers}->{title}) {
        print "\nLogin Denied.  Check Username and Password. (ERR: 001)\n";
        exit(0);
    }
    print "Done!\n";
}

#------------------------------------------------------------------------------#

sub loadChanInfo {
    my $chan = shift;

    my $gotInfo = 0;
    
    while (not $gotInfo) {
        $data = $ua->request(GET $data_url."?channel=$chan"); #&rnd=12345");
        unless ($data->is_success) {
            print "Request Failed.  Sleeping for 60 Seconds.\n";
            sleep(60);
        } else {
            $gotInfo++;
        }
    }

    if ($data->{_headers}->{title}) {
        print "\nLogin Denied.  Check Username and Password. (ERR: 002)\n";
        exit(0);
    }
}

#------------------------------------------------------------------------------#

sub writeFile {
    my $album;

    if (ref($xmlData->{event}->{album})) {
        $album = 'N/A';
    } else {
        $album = $xmlData->{event}->{album};
    }
    
    my $fileFormatInstance = $fileFormat;
    
    $fileFormatInstance =~ s/<ALBUM_ID>/$xmlData->{event}->{albumId}/g;
    $fileFormatInstance =~ s/<TRAC_ID>/$xmlData->{event}->{trackId}/g;
    $fileFormatInstance =~ s/<CHAN_NUM>/$xmlData->{event}->{channelnumber}/g;
    $fileFormatInstance =~ s/<ARTIST_ID>/$xmlData->{event}->{artistId}/g;
    $fileFormatInstance =~ s/<CHAN_NAME>/$xmlData->{event}->{channelname}/g;
    $fileFormatInstance =~ s/<ARTIST>/$xmlData->{event}->{artist}/g;
    $fileFormatInstance =~ s/<SONGNAME>/$xmlData->{event}->{songtitle}/g;
    $fileFormatInstance =~ s/<ALBUM>/$album/g;
    $fileFormatInstance =~ s/<LINK_URL>/$xmlData->{event}->{linkURL}/g;

    $fileFormatInstance =~ s/quot;//g;
    
    open (FILE, ">SongInfo.txt");
    print FILE $fileFormatInstance;
    print scalar(localtime), " - $fileFormatInstance\n";
    close (FILE);
    
    $CONSOLE->Title($fileFormatInstance);
}

#------------------------------------------------------------------------------#


authUser();

my @userData = split /\|/,$data->{_request}->{_headers}->{cookie};
   
print "Welcome $userData[7] $userData[8]!\n";

my @songNameCache = ();
$songNameCache[$arraySize] = undef;
print "Loading Channel $chanNum\n";
while (1) {

    loadChanInfo($chanNum);
    my $xml = XML::Simple->new();
    $data->{_content} =~ s/^\s+//;
    $xmlData = $xml->XMLin($data->{_content});

    unless ($xmlData->{authenticateduser} eq 'true') {
        authUser();
        next;
    }

    # print Dumper $xmlData;

    my $foundSong = 0;
    for (my $index = $arraySize; $index >= 0; $index--) {
        if ($songNameCache[$index] eq "$xmlData->{event}->{songtitle}") {
            print "DBG: Song ($songNameCache[$index]) found in cache at position $index!\n" if $DEBUG;
            unless ($index == $arraySize) {
                print "DBG: Pushing ($songNameCache[$index]) on array.\n" if $DEBUG;
                my $removedSong = shift (@songNameCache);
                print "DBG: Shifting old song $removedSong off array.\n" if $DEBUG;
                push @songNameCache, $xmlData->{event}->{songtitle};
            } else {
                print "DBG: Song ($songNameCache[$index]) already at the top of the array.\n" if $DEBUG;
            }
            $foundSong++;
            last;    
        }
    }
        
    unless ($foundSong) {
        print "DBG: Pushing new song ($xmlData->{event}->{songtitle}) on array.\n" if $DEBUG;
        my $removedSong = shift (@songNameCache);
        print "DBG: Shifting old song ($removedSong) off array.\n" if $DEBUG;
        push @songNameCache, $xmlData->{event}->{songtitle};
        writeFile();

    }
    
    print "DBG: Dumping songNameChange Array:\n" if $DEBUG;    
    print Dumper \@songNameCache if $DEBUG;

    sleep($songRequestInterval);
}