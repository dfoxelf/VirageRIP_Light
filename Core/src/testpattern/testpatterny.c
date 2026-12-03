/* A Bison parser, made by GNU Bison 3.8.2.  */

/* Bison implementation for Yacc-like parsers in C

   Copyright (C) 1984, 1989-1990, 2000-2015, 2018-2021 Free Software Foundation,
   Inc.

   This program is free software: you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation, either version 3 of the License, or
   (at your option) any later version.

   This program is distributed in the hope that it will be useful,
   but WITHOUT ANY WARRANTY; without even the implied warranty of
   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
   GNU General Public License for more details.

   You should have received a copy of the GNU General Public License
   along with this program.  If not, see <https://www.gnu.org/licenses/>.  */

/* As a special exception, you may create a larger work that contains
   part or all of the Bison parser skeleton and distribute that work
   under terms of your choice, so long as that work isn't itself a
   parser generator using the skeleton or a modified version thereof
   as a parser skeleton.  Alternatively, if you modify or redistribute
   the parser skeleton itself, you may (at your option) remove this
   special exception, which will cause the skeleton and the resulting
   Bison output files to be licensed under the GNU General Public
   License without this special exception.

   This special exception was added by the Free Software Foundation in
   version 2.2 of Bison.  */

/* C LALR(1) parser skeleton written by Richard Stallman, by
   simplifying the original so-called "semantic" parser.  */

/* DO NOT RELY ON FEATURES THAT ARE NOT DOCUMENTED in the manual,
   especially those whose name start with YY_ or yy_.  They are
   private implementation details that can be changed or removed.  */

/* All symbols defined below should begin with yy or YY, to avoid
   infringing on user name space.  This should be done even for local
   variables, as they might otherwise be expanded by user macros.
   There are some unavoidable exceptions within include files to
   define necessary library symbols; they are noted "INFRINGES ON
   USER NAME SPACE" below.  */

/* Identify Bison output, and Bison version.  */
#define YYBISON 30802

/* Bison version string.  */
#define YYBISON_VERSION "3.8.2"

/* Skeleton name.  */
#define YYSKELETON_NAME "yacc.c"

/* Pure parsers.  */
#define YYPURE 0

/* Push parsers.  */
#define YYPUSH 0

/* Pull parsers.  */
#define YYPULL 1




/* First part of user prologue.  */
#line 24 "testpatterny.y"


#ifdef HAVE_CONFIG_H
#include <config.h>
#endif

#include <string.h>
#include <strings.h>
#include <stdio.h>
#include <stdlib.h>
#include "testpattern.h"
#include "testpattern-target.h"
static double target_unit_mm(void){return global_size_mode==SIZE_IN?25.4:global_size_mode==SIZE_PT?25.4/72:1;}

extern int mylineno;

extern int yylex(void);
char *quotestrip(const char *i);
char *endstrip(const char *i);

extern char* yytext;

static int yyerror( const char *s )
{
	fprintf(stderr,"stdin:%d: %s before '%s'\n",mylineno,s,yytext);
	return 0;
}

typedef struct
{
  const char *name;
  int channel;
} color_t;

static color_t color_map[] =
  {
    { "black", 0 },
    { "cyan", 1 },
    { "red", 1 },
    { "magenta", 2 },
    { "green", 2 },
    { "yellow", 3 },
    { "blue", 3 },
    { "l_black", 4 },
    { "l_cyan", 5 },
    { "l_magenta", 6 },
    { "d_yellow", 4 },
    { "l_l_black", 7 },
    { NULL, -1 }
  };

static int current_index = 0;
static testpattern_t *current_testpattern;
extern FILE *yyin;

static int
find_color(const char *name)
{
  int i = 0;
  while (color_map[i].name)
    {
      if (strcasecmp(color_map[i].name, name) == 0)
	return color_map[i].channel;
      i++;
    }
  return -1;
}


#line 141 "testpatterny.c"

# ifndef YY_CAST
#  ifdef __cplusplus
#   define YY_CAST(Type, Val) static_cast<Type> (Val)
#   define YY_REINTERPRET_CAST(Type, Val) reinterpret_cast<Type> (Val)
#  else
#   define YY_CAST(Type, Val) ((Type) (Val))
#   define YY_REINTERPRET_CAST(Type, Val) ((Type) (Val))
#  endif
# endif
# ifndef YY_NULLPTR
#  if defined __cplusplus
#   if 201103L <= __cplusplus
#    define YY_NULLPTR nullptr
#   else
#    define YY_NULLPTR 0
#   endif
#  else
#   define YY_NULLPTR ((void*)0)
#  endif
# endif

#include "testpatterny.h"
/* Symbol kind.  */
enum yysymbol_kind_t
{
  YYSYMBOL_YYEMPTY = -2,
  YYSYMBOL_YYEOF = 0,                      /* "end of file"  */
  YYSYMBOL_YYerror = 1,                    /* error  */
  YYSYMBOL_YYUNDEF = 2,                    /* "invalid token"  */
  YYSYMBOL_tINT = 3,                       /* tINT  */
  YYSYMBOL_tDOUBLE = 4,                    /* tDOUBLE  */
  YYSYMBOL_tSTRING = 5,                    /* tSTRING  */
  YYSYMBOL_COLOR = 6,                      /* COLOR  */
  YYSYMBOL_GAMMA = 7,                      /* GAMMA  */
  YYSYMBOL_LEVEL = 8,                      /* LEVEL  */
  YYSYMBOL_STEPS = 9,                      /* STEPS  */
  YYSYMBOL_INK_LIMIT = 10,                 /* INK_LIMIT  */
  YYSYMBOL_PRINTER = 11,                   /* PRINTER  */
  YYSYMBOL_PARAMETER = 12,                 /* PARAMETER  */
  YYSYMBOL_PARAMETER_INT = 13,             /* PARAMETER_INT  */
  YYSYMBOL_PARAMETER_BOOL = 14,            /* PARAMETER_BOOL  */
  YYSYMBOL_PARAMETER_FLOAT = 15,           /* PARAMETER_FLOAT  */
  YYSYMBOL_PARAMETER_CURVE = 16,           /* PARAMETER_CURVE  */
  YYSYMBOL_DENSITY = 17,                   /* DENSITY  */
  YYSYMBOL_TOP = 18,                       /* TOP  */
  YYSYMBOL_LEFT = 19,                      /* LEFT  */
  YYSYMBOL_SIZE_MODE = 20,                 /* SIZE_MODE  */
  YYSYMBOL_RELATIVE = 21,                  /* RELATIVE  */
  YYSYMBOL_PT = 22,                        /* PT  */
  YYSYMBOL_IN = 23,                        /* IN  */
  YYSYMBOL_MM = 24,                        /* MM  */
  YYSYMBOL_HSIZE = 25,                     /* HSIZE  */
  YYSYMBOL_VSIZE = 26,                     /* VSIZE  */
  YYSYMBOL_BLACKLINE = 27,                 /* BLACKLINE  */
  YYSYMBOL_COLORLINE = 28,                 /* COLORLINE  */
  YYSYMBOL_NOSCALE = 29,                   /* NOSCALE  */
  YYSYMBOL_PATTERN = 30,                   /* PATTERN  */
  YYSYMBOL_XPATTERN = 31,                  /* XPATTERN  */
  YYSYMBOL_EXTENDED = 32,                  /* EXTENDED  */
  YYSYMBOL_IMAGE = 33,                     /* IMAGE  */
  YYSYMBOL_GRID = 34,                      /* GRID  */
  YYSYMBOL_SEMI = 35,                      /* SEMI  */
  YYSYMBOL_CHANNEL = 36,                   /* CHANNEL  */
  YYSYMBOL_CMYK = 37,                      /* CMYK  */
  YYSYMBOL_KCMY = 38,                      /* KCMY  */
  YYSYMBOL_RGB = 39,                       /* RGB  */
  YYSYMBOL_CMY = 40,                       /* CMY  */
  YYSYMBOL_GRAY = 41,                      /* GRAY  */
  YYSYMBOL_WHITE = 42,                     /* WHITE  */
  YYSYMBOL_MODE = 43,                      /* MODE  */
  YYSYMBOL_PAGESIZE = 44,                  /* PAGESIZE  */
  YYSYMBOL_ROUND = 45,                     /* ROUND  */
  YYSYMBOL_MESSAGE = 46,                   /* MESSAGE  */
  YYSYMBOL_OUTPUT = 47,                    /* OUTPUT  */
  YYSYMBOL_START_JOB = 48,                 /* START_JOB  */
  YYSYMBOL_END_JOB = 49,                   /* END_JOB  */
  YYSYMBOL_END = 50,                       /* END  */
  YYSYMBOL_TARGET = 51,                    /* TARGET  */
  YYSYMBOL_TARGET_OPTION = 52,             /* TARGET_OPTION  */
  YYSYMBOL_TARGET_INFO = 53,               /* TARGET_INFO  */
  YYSYMBOL_TARGET_PAGE = 54,               /* TARGET_PAGE  */
  YYSYMBOL_TARGET_RECT = 55,               /* TARGET_RECT  */
  YYSYMBOL_TARGET_RAMP = 56,               /* TARGET_RAMP  */
  YYSYMBOL_TARGET_VRAMP = 57,              /* TARGET_VRAMP  */
  YYSYMBOL_TARGET_RADIAL = 58,             /* TARGET_RADIAL  */
  YYSYMBOL_TARGET_LABEL = 59,              /* TARGET_LABEL  */
  YYSYMBOL_INVALID = 60,                   /* INVALID  */
  YYSYMBOL_YYACCEPT = 61,                  /* $accept  */
  YYSYMBOL_NUMBER = 62,                    /* NUMBER  */
  YYSYMBOL_cmykspec = 63,                  /* cmykspec  */
  YYSYMBOL_kcmyspec = 64,                  /* kcmyspec  */
  YYSYMBOL_rgbspec = 65,                   /* rgbspec  */
  YYSYMBOL_cmyspec = 66,                   /* cmyspec  */
  YYSYMBOL_grayspec = 67,                  /* grayspec  */
  YYSYMBOL_whitespec = 68,                 /* whitespec  */
  YYSYMBOL_extendedspec = 69,              /* extendedspec  */
  YYSYMBOL_modespec1 = 70,                 /* modespec1  */
  YYSYMBOL_modespec2 = 71,                 /* modespec2  */
  YYSYMBOL_modespec = 72,                  /* modespec  */
  YYSYMBOL_round = 73,                     /* round  */
  YYSYMBOL_inputspec = 74,                 /* inputspec  */
  YYSYMBOL_level = 75,                     /* level  */
  YYSYMBOL_channel_level = 76,             /* channel_level  */
  YYSYMBOL_gamma = 77,                     /* gamma  */
  YYSYMBOL_channel_gamma = 78,             /* channel_gamma  */
  YYSYMBOL_global_gamma = 79,              /* global_gamma  */
  YYSYMBOL_steps = 80,                     /* steps  */
  YYSYMBOL_ink_limit = 81,                 /* ink_limit  */
  YYSYMBOL_printer = 82,                   /* printer  */
  YYSYMBOL_page_size_name = 83,            /* page_size_name  */
  YYSYMBOL_page_size_custom = 84,          /* page_size_custom  */
  YYSYMBOL_page_size = 85,                 /* page_size  */
  YYSYMBOL_parameter_string = 86,          /* parameter_string  */
  YYSYMBOL_parameter_int = 87,             /* parameter_int  */
  YYSYMBOL_parameter_bool = 88,            /* parameter_bool  */
  YYSYMBOL_parameter_float = 89,           /* parameter_float  */
  YYSYMBOL_parameter_curve = 90,           /* parameter_curve  */
  YYSYMBOL_parameter = 91,                 /* parameter  */
  YYSYMBOL_density = 92,                   /* density  */
  YYSYMBOL_top = 93,                       /* top  */
  YYSYMBOL_left = 94,                      /* left  */
  YYSYMBOL_size_relative = 95,             /* size_relative  */
  YYSYMBOL_size_in = 96,                   /* size_in  */
  YYSYMBOL_size_pt = 97,                   /* size_pt  */
  YYSYMBOL_size_mm = 98,                   /* size_mm  */
  YYSYMBOL_size_mode_1 = 99,               /* size_mode_1  */
  YYSYMBOL_size_mode = 100,                /* size_mode  */
  YYSYMBOL_hsize = 101,                    /* hsize  */
  YYSYMBOL_vsize = 102,                    /* vsize  */
  YYSYMBOL_blackline = 103,                /* blackline  */
  YYSYMBOL_colorline = 104,                /* colorline  */
  YYSYMBOL_noscale = 105,                  /* noscale  */
  YYSYMBOL_color_block1 = 106,             /* color_block1  */
  YYSYMBOL_color_blocks1a = 107,           /* color_blocks1a  */
  YYSYMBOL_color_blocks1b = 108,           /* color_blocks1b  */
  YYSYMBOL_color_blocks1 = 109,            /* color_blocks1  */
  YYSYMBOL_color_block2a = 110,            /* color_block2a  */
  YYSYMBOL_color_block2b = 111,            /* color_block2b  */
  YYSYMBOL_color_block2 = 112,             /* color_block2  */
  YYSYMBOL_color_blocks2a = 113,           /* color_blocks2a  */
  YYSYMBOL_color_blocks2 = 114,            /* color_blocks2  */
  YYSYMBOL_color_blocks = 115,             /* color_blocks  */
  YYSYMBOL_patvars = 116,                  /* patvars  */
  YYSYMBOL_pattern = 117,                  /* pattern  */
  YYSYMBOL_xpattern = 118,                 /* xpattern  */
  YYSYMBOL_grid = 119,                     /* grid  */
  YYSYMBOL_image = 120,                    /* image  */
  YYSYMBOL_Message = 121,                  /* Message  */
  YYSYMBOL_Messages = 122,                 /* Messages  */
  YYSYMBOL_message = 123,                  /* message  */
  YYSYMBOL_Output0 = 124,                  /* Output0  */
  YYSYMBOL_Output1 = 125,                  /* Output1  */
  YYSYMBOL_output = 126,                   /* output  */
  YYSYMBOL_start_job = 127,                /* start_job  */
  YYSYMBOL_end_job = 128,                  /* end_job  */
  YYSYMBOL_target_decl = 129,              /* target_decl  */
  YYSYMBOL_target_key = 130,               /* target_key  */
  YYSYMBOL_target_option = 131,            /* target_option  */
  YYSYMBOL_target_info_key = 132,          /* target_info_key  */
  YYSYMBOL_target_info = 133,              /* target_info  */
  YYSYMBOL_target_page = 134,              /* target_page  */
  YYSYMBOL_target_rect = 135,              /* target_rect  */
  YYSYMBOL_target_ramp = 136,              /* target_ramp  */
  YYSYMBOL_target_vramp = 137,             /* target_vramp  */
  YYSYMBOL_target_radial = 138,            /* target_radial  */
  YYSYMBOL_target_label = 139,             /* target_label  */
  YYSYMBOL_target_command = 140,           /* target_command  */
  YYSYMBOL_A_Rule = 141,                   /* A_Rule  */
  YYSYMBOL_Rule = 142,                     /* Rule  */
  YYSYMBOL_A_Pattern = 143,                /* A_Pattern  */
  YYSYMBOL_Pattern = 144,                  /* Pattern  */
  YYSYMBOL_Patterns = 145,                 /* Patterns  */
  YYSYMBOL_Image = 146,                    /* Image  */
  YYSYMBOL_Rules = 147,                    /* Rules  */
  YYSYMBOL_Print = 148,                    /* Print  */
  YYSYMBOL_EOF = 149,                      /* EOF  */
  YYSYMBOL_Thing = 150,                    /* Thing  */
  YYSYMBOL_151_1 = 151                     /* $@1  */
};
typedef enum yysymbol_kind_t yysymbol_kind_t;




#ifdef short
# undef short
#endif

/* On compilers that do not define __PTRDIFF_MAX__ etc., make sure
   <limits.h> and (if available) <stdint.h> are included
   so that the code can choose integer types of a good width.  */

#ifndef __PTRDIFF_MAX__
# include <limits.h> /* INFRINGES ON USER NAME SPACE */
# if defined __STDC_VERSION__ && 199901 <= __STDC_VERSION__
#  include <stdint.h> /* INFRINGES ON USER NAME SPACE */
#  define YY_STDINT_H
# endif
#endif

/* Narrow types that promote to a signed type and that can represent a
   signed or unsigned integer of at least N bits.  In tables they can
   save space and decrease cache pressure.  Promoting to a signed type
   helps avoid bugs in integer arithmetic.  */

#ifdef __INT_LEAST8_MAX__
typedef __INT_LEAST8_TYPE__ yytype_int8;
#elif defined YY_STDINT_H
typedef int_least8_t yytype_int8;
#else
typedef signed char yytype_int8;
#endif

#ifdef __INT_LEAST16_MAX__
typedef __INT_LEAST16_TYPE__ yytype_int16;
#elif defined YY_STDINT_H
typedef int_least16_t yytype_int16;
#else
typedef short yytype_int16;
#endif

/* Work around bug in HP-UX 11.23, which defines these macros
   incorrectly for preprocessor constants.  This workaround can likely
   be removed in 2023, as HPE has promised support for HP-UX 11.23
   (aka HP-UX 11i v2) only through the end of 2022; see Table 2 of
   <https://h20195.www2.hpe.com/V2/getpdf.aspx/4AA4-7673ENW.pdf>.  */
#ifdef __hpux
# undef UINT_LEAST8_MAX
# undef UINT_LEAST16_MAX
# define UINT_LEAST8_MAX 255
# define UINT_LEAST16_MAX 65535
#endif

#if defined __UINT_LEAST8_MAX__ && __UINT_LEAST8_MAX__ <= __INT_MAX__
typedef __UINT_LEAST8_TYPE__ yytype_uint8;
#elif (!defined __UINT_LEAST8_MAX__ && defined YY_STDINT_H \
       && UINT_LEAST8_MAX <= INT_MAX)
typedef uint_least8_t yytype_uint8;
#elif !defined __UINT_LEAST8_MAX__ && UCHAR_MAX <= INT_MAX
typedef unsigned char yytype_uint8;
#else
typedef short yytype_uint8;
#endif

#if defined __UINT_LEAST16_MAX__ && __UINT_LEAST16_MAX__ <= __INT_MAX__
typedef __UINT_LEAST16_TYPE__ yytype_uint16;
#elif (!defined __UINT_LEAST16_MAX__ && defined YY_STDINT_H \
       && UINT_LEAST16_MAX <= INT_MAX)
typedef uint_least16_t yytype_uint16;
#elif !defined __UINT_LEAST16_MAX__ && USHRT_MAX <= INT_MAX
typedef unsigned short yytype_uint16;
#else
typedef int yytype_uint16;
#endif

#ifndef YYPTRDIFF_T
# if defined __PTRDIFF_TYPE__ && defined __PTRDIFF_MAX__
#  define YYPTRDIFF_T __PTRDIFF_TYPE__
#  define YYPTRDIFF_MAXIMUM __PTRDIFF_MAX__
# elif defined PTRDIFF_MAX
#  ifndef ptrdiff_t
#   include <stddef.h> /* INFRINGES ON USER NAME SPACE */
#  endif
#  define YYPTRDIFF_T ptrdiff_t
#  define YYPTRDIFF_MAXIMUM PTRDIFF_MAX
# else
#  define YYPTRDIFF_T long
#  define YYPTRDIFF_MAXIMUM LONG_MAX
# endif
#endif

#ifndef YYSIZE_T
# ifdef __SIZE_TYPE__
#  define YYSIZE_T __SIZE_TYPE__
# elif defined size_t
#  define YYSIZE_T size_t
# elif defined __STDC_VERSION__ && 199901 <= __STDC_VERSION__
#  include <stddef.h> /* INFRINGES ON USER NAME SPACE */
#  define YYSIZE_T size_t
# else
#  define YYSIZE_T unsigned
# endif
#endif

#define YYSIZE_MAXIMUM                                  \
  YY_CAST (YYPTRDIFF_T,                                 \
           (YYPTRDIFF_MAXIMUM < YY_CAST (YYSIZE_T, -1)  \
            ? YYPTRDIFF_MAXIMUM                         \
            : YY_CAST (YYSIZE_T, -1)))

#define YYSIZEOF(X) YY_CAST (YYPTRDIFF_T, sizeof (X))


/* Stored state numbers (used for stacks). */
typedef yytype_uint8 yy_state_t;

/* State numbers in computations.  */
typedef int yy_state_fast_t;

#ifndef YY_
# if defined YYENABLE_NLS && YYENABLE_NLS
#  if ENABLE_NLS
#   include <libintl.h> /* INFRINGES ON USER NAME SPACE */
#   define YY_(Msgid) dgettext ("bison-runtime", Msgid)
#  endif
# endif
# ifndef YY_
#  define YY_(Msgid) Msgid
# endif
#endif


#ifndef YY_ATTRIBUTE_PURE
# if defined __GNUC__ && 2 < __GNUC__ + (96 <= __GNUC_MINOR__)
#  define YY_ATTRIBUTE_PURE __attribute__ ((__pure__))
# else
#  define YY_ATTRIBUTE_PURE
# endif
#endif

#ifndef YY_ATTRIBUTE_UNUSED
# if defined __GNUC__ && 2 < __GNUC__ + (7 <= __GNUC_MINOR__)
#  define YY_ATTRIBUTE_UNUSED __attribute__ ((__unused__))
# else
#  define YY_ATTRIBUTE_UNUSED
# endif
#endif

/* Suppress unused-variable warnings by "using" E.  */
#if ! defined lint || defined __GNUC__
# define YY_USE(E) ((void) (E))
#else
# define YY_USE(E) /* empty */
#endif

/* Suppress an incorrect diagnostic about yylval being uninitialized.  */
#if defined __GNUC__ && ! defined __ICC && 406 <= __GNUC__ * 100 + __GNUC_MINOR__
# if __GNUC__ * 100 + __GNUC_MINOR__ < 407
#  define YY_IGNORE_MAYBE_UNINITIALIZED_BEGIN                           \
    _Pragma ("GCC diagnostic push")                                     \
    _Pragma ("GCC diagnostic ignored \"-Wuninitialized\"")
# else
#  define YY_IGNORE_MAYBE_UNINITIALIZED_BEGIN                           \
    _Pragma ("GCC diagnostic push")                                     \
    _Pragma ("GCC diagnostic ignored \"-Wuninitialized\"")              \
    _Pragma ("GCC diagnostic ignored \"-Wmaybe-uninitialized\"")
# endif
# define YY_IGNORE_MAYBE_UNINITIALIZED_END      \
    _Pragma ("GCC diagnostic pop")
#else
# define YY_INITIAL_VALUE(Value) Value
#endif
#ifndef YY_IGNORE_MAYBE_UNINITIALIZED_BEGIN
# define YY_IGNORE_MAYBE_UNINITIALIZED_BEGIN
# define YY_IGNORE_MAYBE_UNINITIALIZED_END
#endif
#ifndef YY_INITIAL_VALUE
# define YY_INITIAL_VALUE(Value) /* Nothing. */
#endif

#if defined __cplusplus && defined __GNUC__ && ! defined __ICC && 6 <= __GNUC__
# define YY_IGNORE_USELESS_CAST_BEGIN                          \
    _Pragma ("GCC diagnostic push")                            \
    _Pragma ("GCC diagnostic ignored \"-Wuseless-cast\"")
# define YY_IGNORE_USELESS_CAST_END            \
    _Pragma ("GCC diagnostic pop")
#endif
#ifndef YY_IGNORE_USELESS_CAST_BEGIN
# define YY_IGNORE_USELESS_CAST_BEGIN
# define YY_IGNORE_USELESS_CAST_END
#endif


#define YY_ASSERT(E) ((void) (0 && (E)))

#if !defined yyoverflow

/* The parser invokes alloca or malloc; define the necessary symbols.  */

# ifdef YYSTACK_USE_ALLOCA
#  if YYSTACK_USE_ALLOCA
#   ifdef __GNUC__
#    define YYSTACK_ALLOC __builtin_alloca
#   elif defined __BUILTIN_VA_ARG_INCR
#    include <alloca.h> /* INFRINGES ON USER NAME SPACE */
#   elif defined _AIX
#    define YYSTACK_ALLOC __alloca
#   elif defined _MSC_VER
#    include <malloc.h> /* INFRINGES ON USER NAME SPACE */
#    define alloca _alloca
#   else
#    define YYSTACK_ALLOC alloca
#    if ! defined _ALLOCA_H && ! defined EXIT_SUCCESS
#     include <stdlib.h> /* INFRINGES ON USER NAME SPACE */
      /* Use EXIT_SUCCESS as a witness for stdlib.h.  */
#     ifndef EXIT_SUCCESS
#      define EXIT_SUCCESS 0
#     endif
#    endif
#   endif
#  endif
# endif

# ifdef YYSTACK_ALLOC
   /* Pacify GCC's 'empty if-body' warning.  */
#  define YYSTACK_FREE(Ptr) do { /* empty */; } while (0)
#  ifndef YYSTACK_ALLOC_MAXIMUM
    /* The OS might guarantee only one guard page at the bottom of the stack,
       and a page size can be as small as 4096 bytes.  So we cannot safely
       invoke alloca (N) if N exceeds 4096.  Use a slightly smaller number
       to allow for a few compiler-allocated temporary stack slots.  */
#   define YYSTACK_ALLOC_MAXIMUM 4032 /* reasonable circa 2006 */
#  endif
# else
#  define YYSTACK_ALLOC YYMALLOC
#  define YYSTACK_FREE YYFREE
#  ifndef YYSTACK_ALLOC_MAXIMUM
#   define YYSTACK_ALLOC_MAXIMUM YYSIZE_MAXIMUM
#  endif
#  if (defined __cplusplus && ! defined EXIT_SUCCESS \
       && ! ((defined YYMALLOC || defined malloc) \
             && (defined YYFREE || defined free)))
#   include <stdlib.h> /* INFRINGES ON USER NAME SPACE */
#   ifndef EXIT_SUCCESS
#    define EXIT_SUCCESS 0
#   endif
#  endif
#  ifndef YYMALLOC
#   define YYMALLOC malloc
#   if ! defined malloc && ! defined EXIT_SUCCESS
void *malloc (YYSIZE_T); /* INFRINGES ON USER NAME SPACE */
#   endif
#  endif
#  ifndef YYFREE
#   define YYFREE free
#   if ! defined free && ! defined EXIT_SUCCESS
void free (void *); /* INFRINGES ON USER NAME SPACE */
#   endif
#  endif
# endif
#endif /* !defined yyoverflow */

#if (! defined yyoverflow \
     && (! defined __cplusplus \
         || (defined YYSTYPE_IS_TRIVIAL && YYSTYPE_IS_TRIVIAL)))

/* A type that is properly aligned for any stack member.  */
union yyalloc
{
  yy_state_t yyss_alloc;
  YYSTYPE yyvs_alloc;
};

/* The size of the maximum gap between one aligned stack and the next.  */
# define YYSTACK_GAP_MAXIMUM (YYSIZEOF (union yyalloc) - 1)

/* The size of an array large to enough to hold all stacks, each with
   N elements.  */
# define YYSTACK_BYTES(N) \
     ((N) * (YYSIZEOF (yy_state_t) + YYSIZEOF (YYSTYPE)) \
      + YYSTACK_GAP_MAXIMUM)

# define YYCOPY_NEEDED 1

/* Relocate STACK from its old location to the new one.  The
   local variables YYSIZE and YYSTACKSIZE give the old and new number of
   elements in the stack, and YYPTR gives the new location of the
   stack.  Advance YYPTR to a properly aligned location for the next
   stack.  */
# define YYSTACK_RELOCATE(Stack_alloc, Stack)                           \
    do                                                                  \
      {                                                                 \
        YYPTRDIFF_T yynewbytes;                                         \
        YYCOPY (&yyptr->Stack_alloc, Stack, yysize);                    \
        Stack = &yyptr->Stack_alloc;                                    \
        yynewbytes = yystacksize * YYSIZEOF (*Stack) + YYSTACK_GAP_MAXIMUM; \
        yyptr += yynewbytes / YYSIZEOF (*yyptr);                        \
      }                                                                 \
    while (0)

#endif

#if defined YYCOPY_NEEDED && YYCOPY_NEEDED
/* Copy COUNT objects from SRC to DST.  The source and destination do
   not overlap.  */
# ifndef YYCOPY
#  if defined __GNUC__ && 1 < __GNUC__
#   define YYCOPY(Dst, Src, Count) \
      __builtin_memcpy (Dst, Src, YY_CAST (YYSIZE_T, (Count)) * sizeof (*(Src)))
#  else
#   define YYCOPY(Dst, Src, Count)              \
      do                                        \
        {                                       \
          YYPTRDIFF_T yyi;                      \
          for (yyi = 0; yyi < (Count); yyi++)   \
            (Dst)[yyi] = (Src)[yyi];            \
        }                                       \
      while (0)
#  endif
# endif
#endif /* !YYCOPY_NEEDED */

/* YYFINAL -- State number of the termination state.  */
#define YYFINAL  85
/* YYLAST -- Last index in YYTABLE.  */
#define YYLAST   241

/* YYNTOKENS -- Number of terminals.  */
#define YYNTOKENS  61
/* YYNNTS -- Number of nonterminals.  */
#define YYNNTS  91
/* YYNRULES -- Number of rules.  */
#define YYNRULES  157
/* YYNSTATES -- Number of states.  */
#define YYNSTATES  250

/* YYMAXUTOK -- Last valid token kind.  */
#define YYMAXUTOK   315


/* YYTRANSLATE(TOKEN-NUM) -- Symbol number corresponding to TOKEN-NUM
   as returned by yylex, with out-of-bounds checking.  */
#define YYTRANSLATE(YYX)                                \
  (0 <= (YYX) && (YYX) <= YYMAXUTOK                     \
   ? YY_CAST (yysymbol_kind_t, yytranslate[YYX])        \
   : YYSYMBOL_YYUNDEF)

/* YYTRANSLATE[TOKEN-NUM] -- Symbol number corresponding to TOKEN-NUM
   as returned by yylex.  */
static const yytype_int8 yytranslate[] =
{
       0,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     2,     2,     2,     2,
       2,     2,     2,     2,     2,     2,     1,     2,     3,     4,
       5,     6,     7,     8,     9,    10,    11,    12,    13,    14,
      15,    16,    17,    18,    19,    20,    21,    22,    23,    24,
      25,    26,    27,    28,    29,    30,    31,    32,    33,    34,
      35,    36,    37,    38,    39,    40,    41,    42,    43,    44,
      45,    46,    47,    48,    49,    50,    51,    52,    53,    54,
      55,    56,    57,    58,    59,    60
};

#if YYDEBUG
/* YYRLINE[YYN] -- Source line where rule number YYN was defined.  */
static const yytype_int16 yyrline[] =
{
       0,   152,   152,   152,   157,   167,   177,   187,   197,   207,
     217,   227,   227,   227,   227,   227,   227,   227,   230,   238,
     238,   241,   248,   251,   261,   270,   280,   289,   296,   303,
     310,   319,   328,   337,   337,   340,   350,   359,   368,   377,
     391,   391,   391,   391,   391,   393,   400,   407,   414,   421,
     428,   435,   442,   442,   442,   442,   444,   446,   453,   460,
     468,   476,   484,   499,   499,   502,   502,   505,   508,   522,
     535,   535,   538,   538,   541,   541,   544,   544,   547,   562,
     565,   580,   591,   608,   615,   615,   618,   621,   631,   637,
     637,   640,   644,   649,   652,   652,   654,   657,   657,   659,
     662,   665,   668,   671,   674,   677,   680,   680,   680,   680,
     680,   680,   680,   680,   680,   683,   683,   683,   683,   683,
     683,   683,   684,   684,   684,   684,   684,   684,   684,   685,
     685,   685,   685,   685,   685,   686,   686,   686,   686,   686,
     686,   689,   693,   693,   693,   693,   696,   700,   700,   703,
     707,   707,   710,   710,   713,   713,   718,   717
};
#endif

/** Accessing symbol of state STATE.  */
#define YY_ACCESSING_SYMBOL(State) YY_CAST (yysymbol_kind_t, yystos[State])

#if YYDEBUG || 0
/* The user-facing name of the symbol whose (internal) number is
   YYSYMBOL.  No bounds checking.  */
static const char *yysymbol_name (yysymbol_kind_t yysymbol) YY_ATTRIBUTE_UNUSED;

/* YYTNAME[SYMBOL-NUM] -- String name of the symbol SYMBOL-NUM.
   First, the terminals, then, starting at YYNTOKENS, nonterminals.  */
static const char *const yytname[] =
{
  "\"end of file\"", "error", "\"invalid token\"", "tINT", "tDOUBLE",
  "tSTRING", "COLOR", "GAMMA", "LEVEL", "STEPS", "INK_LIMIT", "PRINTER",
  "PARAMETER", "PARAMETER_INT", "PARAMETER_BOOL", "PARAMETER_FLOAT",
  "PARAMETER_CURVE", "DENSITY", "TOP", "LEFT", "SIZE_MODE", "RELATIVE",
  "PT", "IN", "MM", "HSIZE", "VSIZE", "BLACKLINE", "COLORLINE", "NOSCALE",
  "PATTERN", "XPATTERN", "EXTENDED", "IMAGE", "GRID", "SEMI", "CHANNEL",
  "CMYK", "KCMY", "RGB", "CMY", "GRAY", "WHITE", "MODE", "PAGESIZE",
  "ROUND", "MESSAGE", "OUTPUT", "START_JOB", "END_JOB", "END", "TARGET",
  "TARGET_OPTION", "TARGET_INFO", "TARGET_PAGE", "TARGET_RECT",
  "TARGET_RAMP", "TARGET_VRAMP", "TARGET_RADIAL", "TARGET_LABEL",
  "INVALID", "$accept", "NUMBER", "cmykspec", "kcmyspec", "rgbspec",
  "cmyspec", "grayspec", "whitespec", "extendedspec", "modespec1",
  "modespec2", "modespec", "round", "inputspec", "level", "channel_level",
  "gamma", "channel_gamma", "global_gamma", "steps", "ink_limit",
  "printer", "page_size_name", "page_size_custom", "page_size",
  "parameter_string", "parameter_int", "parameter_bool", "parameter_float",
  "parameter_curve", "parameter", "density", "top", "left",
  "size_relative", "size_in", "size_pt", "size_mm", "size_mode_1",
  "size_mode", "hsize", "vsize", "blackline", "colorline", "noscale",
  "color_block1", "color_blocks1a", "color_blocks1b", "color_blocks1",
  "color_block2a", "color_block2b", "color_block2", "color_blocks2a",
  "color_blocks2", "color_blocks", "patvars", "pattern", "xpattern",
  "grid", "image", "Message", "Messages", "message", "Output0", "Output1",
  "output", "start_job", "end_job", "target_decl", "target_key",
  "target_option", "target_info_key", "target_info", "target_page",
  "target_rect", "target_ramp", "target_vramp", "target_radial",
  "target_label", "target_command", "A_Rule", "Rule", "A_Pattern",
  "Pattern", "Patterns", "Image", "Rules", "Print", "EOF", "Thing", "$@1", YY_NULLPTR
};

static const char *
yysymbol_name (yysymbol_kind_t yysymbol)
{
  return yytname[yysymbol];
}
#endif

#define YYPACT_NINF (-202)

#define yypact_value_is_default(Yyn) \
  ((Yyn) == YYPACT_NINF)

#define YYTABLE_NINF (-1)

#define yytable_value_is_error(Yyn) \
  0

/* YYPACT[STATE-NUM] -- Index in YYTABLE of the portion describing
   STATE-NUM.  */
static const yytype_int16 yypact[] =
{
    -202,    23,     5,    41,     3,    15,    51,     8,    54,    55,
      57,    58,    59,    51,    51,    51,     4,    51,    51,    19,
      53,    62,    52,    14,  -202,  -202,    81,  -202,  -202,    90,
      -1,    -4,    51,    94,    95,    96,    97,    98,  -202,  -202,
    -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,
    -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,
    -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,
    -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,
    -202,  -202,    67,  -202,    70,  -202,    51,  -202,    51,  -202,
      51,    51,  -202,  -202,  -202,  -202,    99,   102,   103,    51,
     104,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,
    -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,   105,  -202,
    -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,
    -202,  -202,   107,  -202,  -202,   108,  -202,   109,  -202,  -202,
    -202,  -202,    51,  -202,  -202,   110,    51,    51,    51,    51,
      51,    51,  -202,   113,  -202,    27,  -202,    63,  -202,  -202,
    -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,
    -202,  -202,  -202,  -202,  -202,    51,    51,    51,    51,    51,
     114,    51,    17,   115,  -202,  -202,  -202,  -202,    72,  -202,
      77,  -202,    51,    51,    51,    51,    51,  -202,    51,    17,
      51,   116,    51,    51,  -202,  -202,  -202,  -202,    10,  -202,
    -202,  -202,  -202,  -202,    51,    51,    51,    51,   117,    51,
    -202,    51,    51,    51,  -202,    51,  -202,  -202,    51,    51,
      51,    51,  -202,    51,    51,    51,  -202,  -202,  -202,    51,
      51,    51,    51,  -202,    51,  -202,  -202,  -202,  -202,  -202
};

/* YYDEFACT[STATE-NUM] -- Default reduction number in state STATE-NUM.
   Performed when YYTABLE does not specify something else to do.  Zero
   means the default is an error.  */
static const yytype_uint8 yydefact[] =
{
     150,   156,     0,     0,     0,     0,     0,     0,     0,     0,
       0,     0,     0,     0,     0,     0,     0,     0,     0,     0,
       0,     0,     0,     0,    21,    84,    87,    91,    92,     0,
       0,     0,     0,     0,     0,     0,     0,     0,   139,   132,
     118,   119,   116,   117,   120,   121,   122,   123,    33,    34,
     133,    40,    41,    44,    42,    43,   124,   125,   126,   127,
     138,   128,   129,   130,   140,   131,   134,    89,    90,   135,
     136,   137,   106,   107,   108,   109,   110,   111,   112,   113,
     114,   115,     0,   151,   147,     1,     3,     2,     0,    27,
       0,     0,    28,     3,    29,    30,     0,     0,     0,     0,
       0,    45,    46,    47,    48,    50,    49,    51,    52,    54,
      53,    55,    56,    57,    58,    59,    60,    61,     0,     4,
       5,     6,     7,     8,     9,    11,    12,    13,    14,    15,
      16,    17,    19,    20,    22,     0,    31,    86,    88,    93,
      94,    95,     0,    97,    98,     0,     0,     0,     0,     0,
       0,     0,   141,     0,   149,   152,   153,   154,    26,    25,
      24,    23,    35,    36,    37,    38,    39,    10,    18,    32,
      83,    85,    96,    99,   100,     0,     0,     0,     0,     0,
       0,     0,    74,     0,   142,   143,   144,   145,     0,   148,
       0,   157,     0,     0,     0,     0,     0,    82,     0,    74,
       0,     0,     0,    65,    76,    70,    71,    72,    75,    77,
      80,    81,   146,   155,     0,     0,     0,     0,     0,     0,
      79,     0,     0,     0,    63,    66,    67,    73,     0,     0,
       0,     0,   105,     0,     0,     0,    62,    64,   101,     0,
       0,     0,     0,    68,     0,   102,   103,   104,    78,    69
};

/* YYPGOTO[NTERM-NUM].  */
static const yytype_int16 yypgoto[] =
{
    -202,    -3,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,
    -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,
    -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,
    -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,
    -202,  -202,  -202,  -202,  -202,  -201,  -202,  -202,  -202,  -202,
    -202,   -88,  -202,  -202,   -78,  -202,  -202,  -202,  -202,  -202,
    -202,  -202,   -32,  -202,  -202,  -202,  -202,  -202,  -202,  -202,
    -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,
    -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,  -202,
    -202
};

/* YYDEFGOTO[NTERM-NUM].  */
static const yytype_uint8 yydefgoto[] =
{
       0,   202,   125,   126,   127,   128,   129,   130,   131,   132,
     133,   134,    38,    39,    40,    41,    42,    43,    44,    45,
      46,    47,    48,    49,    50,    51,    52,    53,    54,    55,
      56,    57,    58,    59,   108,   109,   110,   111,   112,    60,
      61,    62,    63,    64,    65,   203,   225,   226,   204,   205,
     206,   207,   208,   209,   210,   199,   184,   185,   186,   154,
     171,   137,    66,    67,    68,    69,    70,    71,    72,   142,
      73,   145,    74,    75,    76,    77,    78,    79,    80,    81,
      82,    83,   188,   189,   155,   156,     1,   157,   191,     2,
      84
};

/* YYTABLE[YYPACT[STATE-NUM]] -- What to do in state STATE-NUM.  If
   positive, shift that token.  If negative, reduce the rule whose
   number is the opposite.  If YYTABLE_NINF, syntax error.  */
static const yytype_uint8 yytable[] =
{
      89,   143,   224,    94,   140,    85,    90,   144,   141,    91,
     101,   102,   103,    95,   113,   114,   200,   135,    92,   136,
      93,    87,   115,   200,   237,   104,   105,   106,   107,   146,
       3,     4,     5,     6,     7,     8,     9,    10,    11,    12,
      13,    14,    15,    16,    86,    87,   201,    88,    17,    18,
      19,    20,    21,   201,    93,    87,   116,   181,   182,    96,
      97,   183,    98,    99,   100,   117,    22,    23,    24,    25,
      26,    27,    28,    25,    29,    30,    31,    32,    33,    34,
      35,    36,    37,   158,   118,   159,   138,   160,   161,   119,
     120,   121,   122,   123,   124,   139,   165,   147,   148,   149,
     150,   151,   152,   153,   162,   163,   164,   212,   167,   166,
     168,   169,   213,   190,   170,   173,   180,   197,   211,   222,
     227,   220,   232,   187,     0,     0,     0,     0,     0,     0,
       0,     0,     0,     0,     0,     0,     0,     0,     0,   172,
       0,     0,     0,   174,   175,   176,   177,   178,   179,     0,
       0,     0,     0,     0,     0,     0,     0,     0,     0,     0,
       0,     0,     0,     0,     0,     0,     0,     0,     0,     0,
       0,     0,   192,   193,   194,   195,   196,     0,   198,     0,
       0,     0,     0,     0,     0,     0,     0,     0,     0,   214,
     215,   216,   217,   218,     0,   219,     0,   221,     0,   223,
       0,     0,     0,     0,     0,     0,     0,     0,     0,     0,
       0,   228,   229,   230,   231,     0,   233,     0,   234,   235,
     236,     0,     0,     0,     0,   238,   239,   240,   241,     0,
     242,   243,   244,     0,     0,     0,   245,   246,   247,   248,
       0,   249
};

static const yytype_int16 yycheck[] =
{
       3,     5,   203,     6,     5,     0,     3,    11,     9,     6,
      13,    14,    15,     5,    17,    18,     6,     3,     3,     5,
       3,     4,     3,     6,   225,    21,    22,    23,    24,    32,
       7,     8,     9,    10,    11,    12,    13,    14,    15,    16,
      17,    18,    19,    20,     3,     4,    36,     6,    25,    26,
      27,    28,    29,    36,     3,     4,     3,    30,    31,     5,
       5,    34,     5,     5,     5,     3,    43,    44,    45,    46,
      47,    48,    49,    46,    51,    52,    53,    54,    55,    56,
      57,    58,    59,    86,    32,    88,     5,    90,    91,    37,
      38,    39,    40,    41,    42,     5,    99,     3,     3,     3,
       3,     3,    35,    33,     5,     3,     3,    35,     3,     5,
       3,     3,    35,    50,     5,     5,     3,     3,     3,     3,
     208,   199,     5,   155,    -1,    -1,    -1,    -1,    -1,    -1,
      -1,    -1,    -1,    -1,    -1,    -1,    -1,    -1,    -1,   142,
      -1,    -1,    -1,   146,   147,   148,   149,   150,   151,    -1,
      -1,    -1,    -1,    -1,    -1,    -1,    -1,    -1,    -1,    -1,
      -1,    -1,    -1,    -1,    -1,    -1,    -1,    -1,    -1,    -1,
      -1,    -1,   175,   176,   177,   178,   179,    -1,   181,    -1,
      -1,    -1,    -1,    -1,    -1,    -1,    -1,    -1,    -1,   192,
     193,   194,   195,   196,    -1,   198,    -1,   200,    -1,   202,
      -1,    -1,    -1,    -1,    -1,    -1,    -1,    -1,    -1,    -1,
      -1,   214,   215,   216,   217,    -1,   219,    -1,   221,   222,
     223,    -1,    -1,    -1,    -1,   228,   229,   230,   231,    -1,
     233,   234,   235,    -1,    -1,    -1,   239,   240,   241,   242,
      -1,   244
};

/* YYSTOS[STATE-NUM] -- The symbol kind of the accessing symbol of
   state STATE-NUM.  */
static const yytype_uint8 yystos[] =
{
       0,   147,   150,     7,     8,     9,    10,    11,    12,    13,
      14,    15,    16,    17,    18,    19,    20,    25,    26,    27,
      28,    29,    43,    44,    45,    46,    47,    48,    49,    51,
      52,    53,    54,    55,    56,    57,    58,    59,    73,    74,
      75,    76,    77,    78,    79,    80,    81,    82,    83,    84,
      85,    86,    87,    88,    89,    90,    91,    92,    93,    94,
     100,   101,   102,   103,   104,   105,   123,   124,   125,   126,
     127,   128,   129,   131,   133,   134,   135,   136,   137,   138,
     139,   140,   141,   142,   151,     0,     3,     4,     6,    62,
       3,     6,     3,     3,    62,     5,     5,     5,     5,     5,
       5,    62,    62,    62,    21,    22,    23,    24,    95,    96,
      97,    98,    99,    62,    62,     3,     3,     3,    32,    37,
      38,    39,    40,    41,    42,    63,    64,    65,    66,    67,
      68,    69,    70,    71,    72,     3,     5,   122,     5,     5,
       5,     9,   130,     5,    11,   132,    62,     3,     3,     3,
       3,     3,    35,    33,   120,   145,   146,   148,    62,    62,
      62,    62,     5,     3,     3,    62,     5,     3,     3,     3,
       5,   121,    62,     5,    62,    62,    62,    62,    62,    62,
       3,    30,    31,    34,   117,   118,   119,   123,   143,   144,
      50,   149,    62,    62,    62,    62,    62,     3,    62,   116,
       6,    36,    62,   106,   109,   110,   111,   112,   113,   114,
     115,     3,    35,    35,    62,    62,    62,    62,    62,    62,
     115,    62,     3,    62,   106,   107,   108,   112,    62,    62,
      62,    62,     5,    62,    62,    62,    62,   106,    62,    62,
      62,    62,    62,    62,    62,    62,    62,    62,    62,    62
};

/* YYR1[RULE-NUM] -- Symbol kind of the left-hand side of rule RULE-NUM.  */
static const yytype_uint8 yyr1[] =
{
       0,    61,    62,    62,    63,    64,    65,    66,    67,    68,
      69,    70,    70,    70,    70,    70,    70,    70,    71,    72,
      72,    73,    74,    75,    76,    77,    78,    79,    80,    81,
      82,    83,    84,    85,    85,    86,    87,    88,    89,    90,
      91,    91,    91,    91,    91,    92,    93,    94,    95,    96,
      97,    98,    99,    99,    99,    99,   100,   101,   102,   103,
     104,   105,   106,   107,   107,   108,   108,   109,   110,   111,
     112,   112,   113,   113,   114,   114,   115,   115,   116,   117,
     118,   119,   120,   121,   122,   122,   123,   124,   125,   126,
     126,   127,   128,   129,   130,   130,   131,   132,   132,   133,
     134,   135,   136,   137,   138,   139,   140,   140,   140,   140,
     140,   140,   140,   140,   140,   141,   141,   141,   141,   141,
     141,   141,   141,   141,   141,   141,   141,   141,   141,   141,
     141,   141,   141,   141,   141,   141,   141,   141,   141,   141,
     141,   142,   143,   143,   143,   143,   144,   145,   145,   146,
     147,   147,   148,   148,   149,   149,   151,   150
};

/* YYR2[RULE-NUM] -- Number of symbols on the right-hand side of rule RULE-NUM.  */
static const yytype_int8 yyr2[] =
{
       0,     2,     1,     1,     1,     1,     1,     1,     1,     1,
       2,     1,     1,     1,     1,     1,     1,     1,     2,     1,
       1,     1,     2,     3,     3,     3,     3,     2,     2,     2,
       2,     2,     3,     1,     1,     3,     3,     3,     3,     3,
       1,     1,     1,     1,     1,     2,     2,     2,     1,     1,
       1,     1,     1,     1,     1,     1,     2,     2,     2,     2,
       2,     2,     3,     1,     2,     0,     1,     2,     4,     5,
       1,     1,     1,     2,     0,     1,     1,     1,     5,     3,
       2,     2,     3,     1,     0,     2,     2,     1,     2,     1,
       1,     1,     1,     2,     1,     1,     3,     1,     1,     3,
       3,     7,     8,     8,     8,     6,     1,     1,     1,     1,
       1,     1,     1,     1,     1,     1,     1,     1,     1,     1,
       1,     1,     1,     1,     1,     1,     1,     1,     1,     1,
       1,     1,     1,     1,     1,     1,     1,     1,     1,     1,
       1,     2,     1,     1,     1,     1,     2,     0,     2,     1,
       0,     2,     1,     1,     0,     2,     0,     4
};


enum { YYENOMEM = -2 };

#define yyerrok         (yyerrstatus = 0)
#define yyclearin       (yychar = YYEMPTY)

#define YYACCEPT        goto yyacceptlab
#define YYABORT         goto yyabortlab
#define YYERROR         goto yyerrorlab
#define YYNOMEM         goto yyexhaustedlab


#define YYRECOVERING()  (!!yyerrstatus)

#define YYBACKUP(Token, Value)                                    \
  do                                                              \
    if (yychar == YYEMPTY)                                        \
      {                                                           \
        yychar = (Token);                                         \
        yylval = (Value);                                         \
        YYPOPSTACK (yylen);                                       \
        yystate = *yyssp;                                         \
        goto yybackup;                                            \
      }                                                           \
    else                                                          \
      {                                                           \
        yyerror (YY_("syntax error: cannot back up")); \
        YYERROR;                                                  \
      }                                                           \
  while (0)

/* Backward compatibility with an undocumented macro.
   Use YYerror or YYUNDEF. */
#define YYERRCODE YYUNDEF


/* Enable debugging if requested.  */
#if YYDEBUG

# ifndef YYFPRINTF
#  include <stdio.h> /* INFRINGES ON USER NAME SPACE */
#  define YYFPRINTF fprintf
# endif

# define YYDPRINTF(Args)                        \
do {                                            \
  if (yydebug)                                  \
    YYFPRINTF Args;                             \
} while (0)




# define YY_SYMBOL_PRINT(Title, Kind, Value, Location)                    \
do {                                                                      \
  if (yydebug)                                                            \
    {                                                                     \
      YYFPRINTF (stderr, "%s ", Title);                                   \
      yy_symbol_print (stderr,                                            \
                  Kind, Value); \
      YYFPRINTF (stderr, "\n");                                           \
    }                                                                     \
} while (0)


/*-----------------------------------.
| Print this symbol's value on YYO.  |
`-----------------------------------*/

static void
yy_symbol_value_print (FILE *yyo,
                       yysymbol_kind_t yykind, YYSTYPE const * const yyvaluep)
{
  FILE *yyoutput = yyo;
  YY_USE (yyoutput);
  if (!yyvaluep)
    return;
  YY_IGNORE_MAYBE_UNINITIALIZED_BEGIN
  YY_USE (yykind);
  YY_IGNORE_MAYBE_UNINITIALIZED_END
}


/*---------------------------.
| Print this symbol on YYO.  |
`---------------------------*/

static void
yy_symbol_print (FILE *yyo,
                 yysymbol_kind_t yykind, YYSTYPE const * const yyvaluep)
{
  YYFPRINTF (yyo, "%s %s (",
             yykind < YYNTOKENS ? "token" : "nterm", yysymbol_name (yykind));

  yy_symbol_value_print (yyo, yykind, yyvaluep);
  YYFPRINTF (yyo, ")");
}

/*------------------------------------------------------------------.
| yy_stack_print -- Print the state stack from its BOTTOM up to its |
| TOP (included).                                                   |
`------------------------------------------------------------------*/

static void
yy_stack_print (yy_state_t *yybottom, yy_state_t *yytop)
{
  YYFPRINTF (stderr, "Stack now");
  for (; yybottom <= yytop; yybottom++)
    {
      int yybot = *yybottom;
      YYFPRINTF (stderr, " %d", yybot);
    }
  YYFPRINTF (stderr, "\n");
}

# define YY_STACK_PRINT(Bottom, Top)                            \
do {                                                            \
  if (yydebug)                                                  \
    yy_stack_print ((Bottom), (Top));                           \
} while (0)


/*------------------------------------------------.
| Report that the YYRULE is going to be reduced.  |
`------------------------------------------------*/

static void
yy_reduce_print (yy_state_t *yyssp, YYSTYPE *yyvsp,
                 int yyrule)
{
  int yylno = yyrline[yyrule];
  int yynrhs = yyr2[yyrule];
  int yyi;
  YYFPRINTF (stderr, "Reducing stack by rule %d (line %d):\n",
             yyrule - 1, yylno);
  /* The symbols being reduced.  */
  for (yyi = 0; yyi < yynrhs; yyi++)
    {
      YYFPRINTF (stderr, "   $%d = ", yyi + 1);
      yy_symbol_print (stderr,
                       YY_ACCESSING_SYMBOL (+yyssp[yyi + 1 - yynrhs]),
                       &yyvsp[(yyi + 1) - (yynrhs)]);
      YYFPRINTF (stderr, "\n");
    }
}

# define YY_REDUCE_PRINT(Rule)          \
do {                                    \
  if (yydebug)                          \
    yy_reduce_print (yyssp, yyvsp, Rule); \
} while (0)

/* Nonzero means print parse trace.  It is left uninitialized so that
   multiple parsers can coexist.  */
int yydebug;
#else /* !YYDEBUG */
# define YYDPRINTF(Args) ((void) 0)
# define YY_SYMBOL_PRINT(Title, Kind, Value, Location)
# define YY_STACK_PRINT(Bottom, Top)
# define YY_REDUCE_PRINT(Rule)
#endif /* !YYDEBUG */


/* YYINITDEPTH -- initial size of the parser's stacks.  */
#ifndef YYINITDEPTH
# define YYINITDEPTH 200
#endif

/* YYMAXDEPTH -- maximum size the stacks can grow to (effective only
   if the built-in stack extension method is used).

   Do not make this value too large; the results are undefined if
   YYSTACK_ALLOC_MAXIMUM < YYSTACK_BYTES (YYMAXDEPTH)
   evaluated with infinite-precision integer arithmetic.  */

#ifndef YYMAXDEPTH
# define YYMAXDEPTH 10000
#endif






/*-----------------------------------------------.
| Release the memory associated to this symbol.  |
`-----------------------------------------------*/

static void
yydestruct (const char *yymsg,
            yysymbol_kind_t yykind, YYSTYPE *yyvaluep)
{
  YY_USE (yyvaluep);
  if (!yymsg)
    yymsg = "Deleting";
  YY_SYMBOL_PRINT (yymsg, yykind, yyvaluep, yylocationp);

  YY_IGNORE_MAYBE_UNINITIALIZED_BEGIN
  YY_USE (yykind);
  YY_IGNORE_MAYBE_UNINITIALIZED_END
}


/* Lookahead token kind.  */
int yychar;

/* The semantic value of the lookahead symbol.  */
YYSTYPE yylval;
/* Number of syntax errors so far.  */
int yynerrs;




/*----------.
| yyparse.  |
`----------*/

int
yyparse (void)
{
    yy_state_fast_t yystate = 0;
    /* Number of tokens to shift before error messages enabled.  */
    int yyerrstatus = 0;

    /* Refer to the stacks through separate pointers, to allow yyoverflow
       to reallocate them elsewhere.  */

    /* Their size.  */
    YYPTRDIFF_T yystacksize = YYINITDEPTH;

    /* The state stack: array, bottom, top.  */
    yy_state_t yyssa[YYINITDEPTH];
    yy_state_t *yyss = yyssa;
    yy_state_t *yyssp = yyss;

    /* The semantic value stack: array, bottom, top.  */
    YYSTYPE yyvsa[YYINITDEPTH];
    YYSTYPE *yyvs = yyvsa;
    YYSTYPE *yyvsp = yyvs;

  int yyn;
  /* The return value of yyparse.  */
  int yyresult;
  /* Lookahead symbol kind.  */
  yysymbol_kind_t yytoken = YYSYMBOL_YYEMPTY;
  /* The variables used to return semantic value and location from the
     action routines.  */
  YYSTYPE yyval;



#define YYPOPSTACK(N)   (yyvsp -= (N), yyssp -= (N))

  /* The number of symbols on the RHS of the reduced rule.
     Keep to zero when no symbol should be popped.  */
  int yylen = 0;

  YYDPRINTF ((stderr, "Starting parse\n"));

  yychar = YYEMPTY; /* Cause a token to be read.  */

  goto yysetstate;


/*------------------------------------------------------------.
| yynewstate -- push a new state, which is found in yystate.  |
`------------------------------------------------------------*/
yynewstate:
  /* In all cases, when you get here, the value and location stacks
     have just been pushed.  So pushing a state here evens the stacks.  */
  yyssp++;


/*--------------------------------------------------------------------.
| yysetstate -- set current state (the top of the stack) to yystate.  |
`--------------------------------------------------------------------*/
yysetstate:
  YYDPRINTF ((stderr, "Entering state %d\n", yystate));
  YY_ASSERT (0 <= yystate && yystate < YYNSTATES);
  YY_IGNORE_USELESS_CAST_BEGIN
  *yyssp = YY_CAST (yy_state_t, yystate);
  YY_IGNORE_USELESS_CAST_END
  YY_STACK_PRINT (yyss, yyssp);

  if (yyss + yystacksize - 1 <= yyssp)
#if !defined yyoverflow && !defined YYSTACK_RELOCATE
    YYNOMEM;
#else
    {
      /* Get the current used size of the three stacks, in elements.  */
      YYPTRDIFF_T yysize = yyssp - yyss + 1;

# if defined yyoverflow
      {
        /* Give user a chance to reallocate the stack.  Use copies of
           these so that the &'s don't force the real ones into
           memory.  */
        yy_state_t *yyss1 = yyss;
        YYSTYPE *yyvs1 = yyvs;

        /* Each stack pointer address is followed by the size of the
           data in use in that stack, in bytes.  This used to be a
           conditional around just the two extra args, but that might
           be undefined if yyoverflow is a macro.  */
        yyoverflow (YY_("memory exhausted"),
                    &yyss1, yysize * YYSIZEOF (*yyssp),
                    &yyvs1, yysize * YYSIZEOF (*yyvsp),
                    &yystacksize);
        yyss = yyss1;
        yyvs = yyvs1;
      }
# else /* defined YYSTACK_RELOCATE */
      /* Extend the stack our own way.  */
      if (YYMAXDEPTH <= yystacksize)
        YYNOMEM;
      yystacksize *= 2;
      if (YYMAXDEPTH < yystacksize)
        yystacksize = YYMAXDEPTH;

      {
        yy_state_t *yyss1 = yyss;
        union yyalloc *yyptr =
          YY_CAST (union yyalloc *,
                   YYSTACK_ALLOC (YY_CAST (YYSIZE_T, YYSTACK_BYTES (yystacksize))));
        if (! yyptr)
          YYNOMEM;
        YYSTACK_RELOCATE (yyss_alloc, yyss);
        YYSTACK_RELOCATE (yyvs_alloc, yyvs);
#  undef YYSTACK_RELOCATE
        if (yyss1 != yyssa)
          YYSTACK_FREE (yyss1);
      }
# endif

      yyssp = yyss + yysize - 1;
      yyvsp = yyvs + yysize - 1;

      YY_IGNORE_USELESS_CAST_BEGIN
      YYDPRINTF ((stderr, "Stack size increased to %ld\n",
                  YY_CAST (long, yystacksize)));
      YY_IGNORE_USELESS_CAST_END

      if (yyss + yystacksize - 1 <= yyssp)
        YYABORT;
    }
#endif /* !defined yyoverflow && !defined YYSTACK_RELOCATE */


  if (yystate == YYFINAL)
    YYACCEPT;

  goto yybackup;


/*-----------.
| yybackup.  |
`-----------*/
yybackup:
  /* Do appropriate processing given the current state.  Read a
     lookahead token if we need one and don't already have one.  */

  /* First try to decide what to do without reference to lookahead token.  */
  yyn = yypact[yystate];
  if (yypact_value_is_default (yyn))
    goto yydefault;

  /* Not known => get a lookahead token if don't already have one.  */

  /* YYCHAR is either empty, or end-of-input, or a valid lookahead.  */
  if (yychar == YYEMPTY)
    {
      YYDPRINTF ((stderr, "Reading a token\n"));
      yychar = yylex ();
    }

  if (yychar <= YYEOF)
    {
      yychar = YYEOF;
      yytoken = YYSYMBOL_YYEOF;
      YYDPRINTF ((stderr, "Now at end of input.\n"));
    }
  else if (yychar == YYerror)
    {
      /* The scanner already issued an error message, process directly
         to error recovery.  But do not keep the error token as
         lookahead, it is too special and may lead us to an endless
         loop in error recovery. */
      yychar = YYUNDEF;
      yytoken = YYSYMBOL_YYerror;
      goto yyerrlab1;
    }
  else
    {
      yytoken = YYTRANSLATE (yychar);
      YY_SYMBOL_PRINT ("Next token is", yytoken, &yylval, &yylloc);
    }

  /* If the proper action on seeing token YYTOKEN is to reduce or to
     detect an error, take that action.  */
  yyn += yytoken;
  if (yyn < 0 || YYLAST < yyn || yycheck[yyn] != yytoken)
    goto yydefault;
  yyn = yytable[yyn];
  if (yyn <= 0)
    {
      if (yytable_value_is_error (yyn))
        goto yyerrlab;
      yyn = -yyn;
      goto yyreduce;
    }

  /* Count tokens shifted since error; after three, turn off error
     status.  */
  if (yyerrstatus)
    yyerrstatus--;

  /* Shift the lookahead token.  */
  YY_SYMBOL_PRINT ("Shifting", yytoken, &yylval, &yylloc);
  yystate = yyn;
  YY_IGNORE_MAYBE_UNINITIALIZED_BEGIN
  *++yyvsp = yylval;
  YY_IGNORE_MAYBE_UNINITIALIZED_END

  /* Discard the shifted token.  */
  yychar = YYEMPTY;
  goto yynewstate;


/*-----------------------------------------------------------.
| yydefault -- do the default action for the current state.  |
`-----------------------------------------------------------*/
yydefault:
  yyn = yydefact[yystate];
  if (yyn == 0)
    goto yyerrlab;
  goto yyreduce;


/*-----------------------------.
| yyreduce -- do a reduction.  |
`-----------------------------*/
yyreduce:
  /* yyn is the number of a rule to reduce with.  */
  yylen = yyr2[yyn];

  /* If YYLEN is nonzero, implement the default value of the action:
     '$$ = $1'.

     Otherwise, the following line sets YYVAL to garbage.
     This behavior is undocumented and Bison
     users should not rely upon it.  Assigning to YYVAL
     unconditionally makes the parser a bit smaller, and it avoids a
     GCC warning that YYVAL may be used uninitialized.  */
  yyval = yyvsp[1-yylen];


  YY_REDUCE_PRINT (yyn);
  switch (yyn)
    {
  case 3: /* NUMBER: tINT  */
#line 153 "testpatterny.y"
        {
	}
#line 1481 "testpatterny.c"
    break;

  case 4: /* cmykspec: CMYK  */
#line 158 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>cmykspec\n");
	  global_image_type = "CMYK";
	  global_channel_depth = 4;
	  global_invert_data = 0;
	}
#line 1493 "testpatterny.c"
    break;

  case 5: /* kcmyspec: KCMY  */
#line 168 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>kcmyspec\n");
	  global_image_type = "KCMY";
	  global_channel_depth = 4;
	  global_invert_data = 0;
	}
#line 1505 "testpatterny.c"
    break;

  case 6: /* rgbspec: RGB  */
#line 178 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>rgbspec\n");
	  global_image_type = "RGB";
	  global_channel_depth = 3;
	  global_invert_data = 1;
	}
#line 1517 "testpatterny.c"
    break;

  case 7: /* cmyspec: CMY  */
#line 188 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>cmyspec\n");
	  global_image_type = "CMY";
	  global_channel_depth = 3;
	  global_invert_data = 0;
	}
#line 1529 "testpatterny.c"
    break;

  case 8: /* grayspec: GRAY  */
#line 198 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>grayspec\n");
	  global_image_type = "Grayscale";
	  global_channel_depth = 1;
	  global_invert_data = 0;
	}
#line 1541 "testpatterny.c"
    break;

  case 9: /* whitespec: WHITE  */
#line 208 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>whitespec\n");
	  global_image_type = "Whitescale";
	  global_channel_depth = 1;
	  global_invert_data = 1;
	}
#line 1553 "testpatterny.c"
    break;

  case 10: /* extendedspec: EXTENDED tINT  */
#line 218 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>extendedspec %d\n", (yyvsp[0].ival));
	  global_image_type = "Raw";
	  global_invert_data = 0;
	  global_channel_depth = (yyvsp[0].ival);
	}
#line 1565 "testpatterny.c"
    break;

  case 18: /* modespec2: modespec1 tINT  */
#line 231 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>modespec2 %d\n", (yyvsp[0].ival));
	  if ((yyvsp[0].ival) == 8 || (yyvsp[0].ival) == 16)
	    global_bit_depth = (yyvsp[0].ival);
	}
#line 1576 "testpatterny.c"
    break;

  case 21: /* round: ROUND  */
#line 242 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>round\n");
	  global_round_size = 1;
	}
#line 1586 "testpatterny.c"
    break;

  case 23: /* level: LEVEL COLOR NUMBER  */
#line 252 "testpatterny.y"
        {
	  int channel = find_color((yyvsp[-1].sval));
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>level %s %f\n", (yyvsp[-1].sval), (yyvsp[0].dval));
	  if (channel >= 0)
	    global_levels[channel] = (yyvsp[0].dval);
	}
#line 1598 "testpatterny.c"
    break;

  case 24: /* channel_level: LEVEL tINT NUMBER  */
#line 262 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>channel_level %d %f\n", (yyvsp[-1].ival), (yyvsp[0].dval));
	  if ((yyvsp[-1].ival) >= 0 && (yyvsp[-1].ival) <= STP_CHANNEL_LIMIT)
	    global_levels[(yyvsp[-1].ival)] = (yyvsp[0].dval);
	}
#line 1609 "testpatterny.c"
    break;

  case 25: /* gamma: GAMMA COLOR NUMBER  */
#line 271 "testpatterny.y"
        {
	  int channel = find_color((yyvsp[-1].sval));
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>gamma %s %f\n", (yyvsp[-1].sval), (yyvsp[0].dval));
	  if (channel >= 0)
	    global_gammas[channel] = (yyvsp[0].dval);
	}
#line 1621 "testpatterny.c"
    break;

  case 26: /* channel_gamma: GAMMA tINT NUMBER  */
#line 281 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>channel_gamma %d %f\n", (yyvsp[-1].ival), (yyvsp[0].dval));
	  if ((yyvsp[-1].ival) >= 0 && (yyvsp[-1].ival) <= STP_CHANNEL_LIMIT)
	    global_gammas[(yyvsp[-1].ival)] = (yyvsp[0].dval);
	}
#line 1632 "testpatterny.c"
    break;

  case 27: /* global_gamma: GAMMA NUMBER  */
#line 290 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>global_gamma %f\n", (yyvsp[0].dval));
	  global_gamma = (yyvsp[0].dval);
	}
#line 1642 "testpatterny.c"
    break;

  case 28: /* steps: STEPS tINT  */
#line 297 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>steps %d\n", (yyvsp[0].ival));
	  global_steps = (yyvsp[0].ival);
	}
#line 1652 "testpatterny.c"
    break;

  case 29: /* ink_limit: INK_LIMIT NUMBER  */
#line 304 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>ink_limit %f\n", (yyvsp[0].dval));
	  global_ink_limit = (yyvsp[0].dval);
	}
#line 1662 "testpatterny.c"
    break;

  case 30: /* printer: PRINTER tSTRING  */
#line 311 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>printer %s\n", (yyvsp[0].sval));
	  global_printer = stp_strdup((yyvsp[0].sval));
	  free((yyvsp[0].sval));
	}
#line 1673 "testpatterny.c"
    break;

  case 31: /* page_size_name: PAGESIZE tSTRING  */
#line 320 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>page_size_name %s\n", (yyvsp[0].sval));
	  stp_set_string_parameter(global_vars, "PageSize", (yyvsp[0].sval));
	  free((yyvsp[0].sval));
	}
#line 1684 "testpatterny.c"
    break;

  case 32: /* page_size_custom: PAGESIZE tINT tINT  */
#line 329 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>page_size_custom %d %d\n", (yyvsp[-1].ival), (yyvsp[0].ival));
	  stp_set_page_width(global_vars, (yyvsp[-1].ival));
	  stp_set_page_height(global_vars, (yyvsp[0].ival));
	}
#line 1695 "testpatterny.c"
    break;

  case 35: /* parameter_string: PARAMETER tSTRING tSTRING  */
#line 341 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>parameter_string %s %s\n", (yyvsp[-1].sval), (yyvsp[0].sval));
	  stp_set_string_parameter(global_vars, (yyvsp[-1].sval), (yyvsp[0].sval));
	  free((yyvsp[-1].sval));
	  free((yyvsp[0].sval));
	}
#line 1707 "testpatterny.c"
    break;

  case 36: /* parameter_int: PARAMETER_INT tSTRING tINT  */
#line 351 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>parameter_int %s %d\n", (yyvsp[-1].sval), (yyvsp[0].ival));
	  stp_set_int_parameter(global_vars, (yyvsp[-1].sval), (yyvsp[0].ival));
	  free((yyvsp[-1].sval));
	}
#line 1718 "testpatterny.c"
    break;

  case 37: /* parameter_bool: PARAMETER_BOOL tSTRING tINT  */
#line 360 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>parameter_bool %s %d\n", (yyvsp[-1].sval), (yyvsp[0].ival));
	  stp_set_boolean_parameter(global_vars, (yyvsp[-1].sval), (yyvsp[0].ival));
	  free((yyvsp[-1].sval));
	}
#line 1729 "testpatterny.c"
    break;

  case 38: /* parameter_float: PARAMETER_FLOAT tSTRING NUMBER  */
#line 369 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>parameter_float %s %f\n", (yyvsp[-1].sval), (yyvsp[0].dval));
	  stp_set_float_parameter(global_vars, (yyvsp[-1].sval), (yyvsp[0].dval));
	  free((yyvsp[-1].sval));
	}
#line 1740 "testpatterny.c"
    break;

  case 39: /* parameter_curve: PARAMETER_CURVE tSTRING tSTRING  */
#line 378 "testpatterny.y"
        {
	  stp_curve_t *curve = stp_curve_create_from_string((yyvsp[0].sval));
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>parameter_curve %s %s\n", (yyvsp[-1].sval), (yyvsp[0].sval));
	  if (curve)
	    {
	      stp_set_curve_parameter(global_vars, (yyvsp[-1].sval), curve);
	      stp_curve_destroy(curve);
	    }
	  free((yyvsp[-1].sval));
	}
#line 1756 "testpatterny.c"
    break;

  case 45: /* density: DENSITY NUMBER  */
#line 394 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>density %f\n", (yyvsp[0].dval));
	  global_density = (yyvsp[0].dval);
	}
#line 1766 "testpatterny.c"
    break;

  case 46: /* top: TOP NUMBER  */
#line 401 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>top %f\n", (yyvsp[0].dval));
	  global_xtop = (yyvsp[0].dval);
	}
#line 1776 "testpatterny.c"
    break;

  case 47: /* left: LEFT NUMBER  */
#line 408 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
 	    fprintf(stderr, ">>>left %f\n", (yyvsp[0].dval));
	  global_xleft = (yyvsp[0].dval);
	}
#line 1786 "testpatterny.c"
    break;

  case 48: /* size_relative: RELATIVE  */
#line 415 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
 	    fprintf(stderr, ">>>relative size\n");
	  global_size_mode = SIZE_RELATIVE;
	}
#line 1796 "testpatterny.c"
    break;

  case 49: /* size_in: IN  */
#line 422 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
 	    fprintf(stderr, ">>>size inches\n");
	  global_size_mode = SIZE_IN;
	}
#line 1806 "testpatterny.c"
    break;

  case 50: /* size_pt: PT  */
#line 429 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
 	    fprintf(stderr, ">>>size pt\n");
	  global_size_mode = SIZE_PT;
	}
#line 1816 "testpatterny.c"
    break;

  case 51: /* size_mm: MM  */
#line 436 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
 	    fprintf(stderr, ">>>size mm\n");
	  global_size_mode = SIZE_MM;
	}
#line 1826 "testpatterny.c"
    break;

  case 57: /* hsize: HSIZE NUMBER  */
#line 447 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>hsize %f\n", (yyvsp[0].dval));
	  global_hsize = (yyvsp[0].dval);
	}
#line 1836 "testpatterny.c"
    break;

  case 58: /* vsize: VSIZE NUMBER  */
#line 454 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>vsize %f\n", (yyvsp[0].dval));
	  global_vsize = (yyvsp[0].dval);
	}
#line 1846 "testpatterny.c"
    break;

  case 59: /* blackline: BLACKLINE tINT  */
#line 461 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>blackline %d\n", (yyvsp[0].ival));
	  global_noblackline = !((yyvsp[0].ival));
	}
#line 1856 "testpatterny.c"
    break;

  case 60: /* colorline: COLORLINE tINT  */
#line 469 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>colorline %d\n", (yyvsp[0].ival));
	  global_colorline = ((yyvsp[0].ival) != 0);
	}
#line 1866 "testpatterny.c"
    break;

  case 61: /* noscale: NOSCALE tINT  */
#line 477 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>noscale %d\n", (yyvsp[0].ival));
	  global_noscale = (yyvsp[0].ival);
	}
#line 1876 "testpatterny.c"
    break;

  case 62: /* color_block1: NUMBER NUMBER NUMBER  */
#line 485 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>color_block1 %f %f %f (%d)\n", (yyvsp[-2].dval), (yyvsp[-1].dval), (yyvsp[0].dval),
		    current_index);
	  if (current_index < STP_CHANNEL_LIMIT)
	    {
	      current_testpattern->d.pattern.mins[current_index] = (yyvsp[-2].dval);
	      current_testpattern->d.pattern.vals[current_index] = (yyvsp[-1].dval);
	      current_testpattern->d.pattern.gammas[current_index] = (yyvsp[0].dval);
	      current_index++;
	    }
	}
#line 1893 "testpatterny.c"
    break;

  case 68: /* color_block2a: COLOR NUMBER NUMBER NUMBER  */
#line 509 "testpatterny.y"
        {
	  int channel = find_color((yyvsp[-3].sval));
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>color_block2a %s %f %f %f\n", (yyvsp[-3].sval), (yyvsp[-2].dval), (yyvsp[-1].dval), (yyvsp[0].dval));
	  if (channel >= 0 && channel < STP_CHANNEL_LIMIT)
	    {
	      current_testpattern->d.pattern.mins[channel] = (yyvsp[-2].dval);
	      current_testpattern->d.pattern.vals[channel] = (yyvsp[-1].dval);
	      current_testpattern->d.pattern.gammas[channel] = (yyvsp[0].dval);
	    }
	}
#line 1909 "testpatterny.c"
    break;

  case 69: /* color_block2b: CHANNEL tINT NUMBER NUMBER NUMBER  */
#line 523 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>color_block2b %d %f %f %f\n", (yyvsp[-3].ival), (yyvsp[-2].dval), (yyvsp[-1].dval), (yyvsp[0].dval));
	  if ((yyvsp[-3].ival) >= 0 && (yyvsp[-3].ival) < STP_CHANNEL_LIMIT)
	    {
	      current_testpattern->d.pattern.mins[(yyvsp[-3].ival)] = (yyvsp[-2].dval);
	      current_testpattern->d.pattern.vals[(yyvsp[-3].ival)] = (yyvsp[-1].dval);
	      current_testpattern->d.pattern.gammas[(yyvsp[-3].ival)] = (yyvsp[0].dval);
	    }
	}
#line 1924 "testpatterny.c"
    break;

  case 78: /* patvars: NUMBER NUMBER NUMBER NUMBER NUMBER  */
#line 548 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>patvars %f %f %f %f %f\n", (yyvsp[-4].dval), (yyvsp[-3].dval), (yyvsp[-2].dval), (yyvsp[-1].dval), (yyvsp[0].dval));
	  current_testpattern->type = E_PATTERN;
	  current_testpattern->d.pattern.lower = (yyvsp[-4].dval);
	  current_testpattern->d.pattern.upper = (yyvsp[-3].dval);
	  current_testpattern->d.pattern.levels[1] = (yyvsp[-2].dval);
	  current_testpattern->d.pattern.levels[2] = (yyvsp[-1].dval);
	  current_testpattern->d.pattern.levels[3] = (yyvsp[0].dval);
	  current_testpattern = get_next_testpattern();
	  current_index = 0;
	}
#line 1941 "testpatterny.c"
    break;

  case 80: /* xpattern: XPATTERN color_blocks  */
#line 566 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>xpattern\n");
	  if (global_channel_depth == 0)
	    {
	      fprintf(stderr, "xpattern may only be used with extended color depth\n");
	      exit(1);
	    }
	  current_testpattern->type = E_XPATTERN;
	  current_testpattern = get_next_testpattern();
	  current_index = 0;
	}
#line 1958 "testpatterny.c"
    break;

  case 81: /* grid: GRID tINT  */
#line 581 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>grid %d\n", (yyvsp[0].ival));
	  current_testpattern->type = E_GRID;
	  current_testpattern->d.grid.ticks = (yyvsp[0].ival);
	  current_testpattern = get_next_testpattern();
	  current_index = 0;
	}
#line 1971 "testpatterny.c"
    break;

  case 82: /* image: IMAGE tINT tINT  */
#line 592 "testpatterny.y"
        {
	  if (getenv("STP_TESTPATTERN_DEBUG"))
	    fprintf(stderr, ">>>image %d %d\n", (yyvsp[-1].ival), (yyvsp[0].ival));
	  current_testpattern->type = E_IMAGE;
	  current_testpattern->d.image.x = (yyvsp[-1].ival);
	  current_testpattern->d.image.y = (yyvsp[0].ival);
	  if (current_testpattern->d.image.x <= 0 ||
	      current_testpattern->d.image.y <= 0)
	    {
	      fprintf(stderr, "image width and height must be greater than zero\n");
	      exit(1);
	    }
	  return 0;
	}
#line 1990 "testpatterny.c"
    break;

  case 83: /* Message: tSTRING  */
#line 609 "testpatterny.y"
        {
	  fprintf(stderr,"%s",(yyvsp[0].sval));
	  free((yyvsp[0].sval));
	}
#line 1999 "testpatterny.c"
    break;

  case 87: /* Output0: OUTPUT  */
#line 622 "testpatterny.y"
        {
	  close_output();
	  if (global_output)
	    free(global_output);
	  global_output = NULL;
	  output = stdout;
	}
#line 2011 "testpatterny.c"
    break;

  case 88: /* Output1: OUTPUT tSTRING  */
#line 632 "testpatterny.y"
        {
	  global_output = (yyvsp[0].sval);
	}
#line 2019 "testpatterny.c"
    break;

  case 91: /* start_job: START_JOB  */
#line 641 "testpatterny.y"
        { start_job = 1; }
#line 2025 "testpatterny.c"
    break;

  case 92: /* end_job: END_JOB  */
#line 645 "testpatterny.y"
        { end_job = 1; }
#line 2031 "testpatterny.c"
    break;

  case 93: /* target_decl: TARGET tSTRING  */
#line 650 "testpatterny.y"
  { int result=tp_target_select((yyvsp[0].sval));free((yyvsp[0].sval));if(result){yyerror(tp_target_error());YYERROR;} }
#line 2037 "testpatterny.c"
    break;

  case 95: /* target_key: STEPS  */
#line 652 "testpatterny.y"
                            { (yyval.sval)=stp_strdup("steps"); }
#line 2043 "testpatterny.c"
    break;

  case 96: /* target_option: TARGET_OPTION target_key NUMBER  */
#line 655 "testpatterny.y"
  { int result=tp_target_option((yyvsp[-1].sval),(yyvsp[0].dval),target_unit_mm());free((yyvsp[-1].sval));if(result){yyerror(tp_target_error());YYERROR;} }
#line 2049 "testpatterny.c"
    break;

  case 98: /* target_info_key: PRINTER  */
#line 657 "testpatterny.y"
                                   { (yyval.sval)=stp_strdup("printer"); }
#line 2055 "testpatterny.c"
    break;

  case 99: /* target_info: TARGET_INFO target_info_key tSTRING  */
#line 660 "testpatterny.y"
  { int result=tp_target_info((yyvsp[-1].sval),(yyvsp[0].sval));free((yyvsp[-1].sval));free((yyvsp[0].sval));if(result){yyerror(tp_target_error());YYERROR;} }
#line 2061 "testpatterny.c"
    break;

  case 100: /* target_page: TARGET_PAGE NUMBER NUMBER  */
#line 663 "testpatterny.y"
  { if(tp_target_page((yyvsp[-1].dval),(yyvsp[0].dval),target_unit_mm())){yyerror(tp_target_error());YYERROR;} }
#line 2067 "testpatterny.c"
    break;

  case 101: /* target_rect: TARGET_RECT tINT NUMBER NUMBER NUMBER NUMBER NUMBER  */
#line 666 "testpatterny.y"
  { if(tp_target_shape(0,(yyvsp[-5].ival),(yyvsp[-4].dval),(yyvsp[-3].dval),(yyvsp[-2].dval),(yyvsp[-1].dval),(yyvsp[0].dval),0,target_unit_mm())){yyerror(tp_target_error());YYERROR;} }
#line 2073 "testpatterny.c"
    break;

  case 102: /* target_ramp: TARGET_RAMP tINT NUMBER NUMBER NUMBER NUMBER NUMBER NUMBER  */
#line 669 "testpatterny.y"
  { if(tp_target_shape(1,(yyvsp[-6].ival),(yyvsp[-5].dval),(yyvsp[-4].dval),(yyvsp[-3].dval),(yyvsp[-2].dval),(yyvsp[-1].dval),(yyvsp[0].dval),target_unit_mm())){yyerror(tp_target_error());YYERROR;} }
#line 2079 "testpatterny.c"
    break;

  case 103: /* target_vramp: TARGET_VRAMP tINT NUMBER NUMBER NUMBER NUMBER NUMBER NUMBER  */
#line 672 "testpatterny.y"
  { if(tp_target_shape(2,(yyvsp[-6].ival),(yyvsp[-5].dval),(yyvsp[-4].dval),(yyvsp[-3].dval),(yyvsp[-2].dval),(yyvsp[-1].dval),(yyvsp[0].dval),target_unit_mm())){yyerror(tp_target_error());YYERROR;} }
#line 2085 "testpatterny.c"
    break;

  case 104: /* target_radial: TARGET_RADIAL tINT NUMBER NUMBER NUMBER NUMBER NUMBER NUMBER  */
#line 675 "testpatterny.y"
  { if(tp_target_shape(3,(yyvsp[-6].ival),(yyvsp[-5].dval),(yyvsp[-4].dval),(yyvsp[-3].dval),(yyvsp[-2].dval),(yyvsp[-1].dval),(yyvsp[0].dval),target_unit_mm())){yyerror(tp_target_error());YYERROR;} }
#line 2091 "testpatterny.c"
    break;

  case 105: /* target_label: TARGET_LABEL tINT NUMBER NUMBER NUMBER tSTRING  */
#line 678 "testpatterny.y"
  { int result=tp_target_text((yyvsp[-4].ival),(yyvsp[-3].dval),(yyvsp[-2].dval),(yyvsp[-1].dval),(yyvsp[0].sval),target_unit_mm());free((yyvsp[0].sval));if(result){yyerror(tp_target_error());YYERROR;} }
#line 2097 "testpatterny.c"
    break;

  case 141: /* Rule: A_Rule SEMI  */
#line 690 "testpatterny.y"
        { global_did_something = 1; }
#line 2103 "testpatterny.c"
    break;

  case 146: /* Pattern: A_Pattern SEMI  */
#line 697 "testpatterny.y"
        { global_did_something = 1; }
#line 2109 "testpatterny.c"
    break;

  case 149: /* Image: image  */
#line 704 "testpatterny.y"
        { global_did_something = 1; }
#line 2115 "testpatterny.c"
    break;

  case 155: /* EOF: END SEMI  */
#line 714 "testpatterny.y"
        { return 0; }
#line 2121 "testpatterny.c"
    break;

  case 156: /* $@1: %empty  */
#line 718 "testpatterny.y"
        {
	  current_testpattern = get_next_testpattern();
	}
#line 2129 "testpatterny.c"
    break;


#line 2133 "testpatterny.c"

      default: break;
    }
  /* User semantic actions sometimes alter yychar, and that requires
     that yytoken be updated with the new translation.  We take the
     approach of translating immediately before every use of yytoken.
     One alternative is translating here after every semantic action,
     but that translation would be missed if the semantic action invokes
     YYABORT, YYACCEPT, or YYERROR immediately after altering yychar or
     if it invokes YYBACKUP.  In the case of YYABORT or YYACCEPT, an
     incorrect destructor might then be invoked immediately.  In the
     case of YYERROR or YYBACKUP, subsequent parser actions might lead
     to an incorrect destructor call or verbose syntax error message
     before the lookahead is translated.  */
  YY_SYMBOL_PRINT ("-> $$ =", YY_CAST (yysymbol_kind_t, yyr1[yyn]), &yyval, &yyloc);

  YYPOPSTACK (yylen);
  yylen = 0;

  *++yyvsp = yyval;

  /* Now 'shift' the result of the reduction.  Determine what state
     that goes to, based on the state we popped back to and the rule
     number reduced by.  */
  {
    const int yylhs = yyr1[yyn] - YYNTOKENS;
    const int yyi = yypgoto[yylhs] + *yyssp;
    yystate = (0 <= yyi && yyi <= YYLAST && yycheck[yyi] == *yyssp
               ? yytable[yyi]
               : yydefgoto[yylhs]);
  }

  goto yynewstate;


/*--------------------------------------.
| yyerrlab -- here on detecting error.  |
`--------------------------------------*/
yyerrlab:
  /* Make sure we have latest lookahead translation.  See comments at
     user semantic actions for why this is necessary.  */
  yytoken = yychar == YYEMPTY ? YYSYMBOL_YYEMPTY : YYTRANSLATE (yychar);
  /* If not already recovering from an error, report this error.  */
  if (!yyerrstatus)
    {
      ++yynerrs;
      yyerror (YY_("syntax error"));
    }

  if (yyerrstatus == 3)
    {
      /* If just tried and failed to reuse lookahead token after an
         error, discard it.  */

      if (yychar <= YYEOF)
        {
          /* Return failure if at end of input.  */
          if (yychar == YYEOF)
            YYABORT;
        }
      else
        {
          yydestruct ("Error: discarding",
                      yytoken, &yylval);
          yychar = YYEMPTY;
        }
    }

  /* Else will try to reuse lookahead token after shifting the error
     token.  */
  goto yyerrlab1;


/*---------------------------------------------------.
| yyerrorlab -- error raised explicitly by YYERROR.  |
`---------------------------------------------------*/
yyerrorlab:
  /* Pacify compilers when the user code never invokes YYERROR and the
     label yyerrorlab therefore never appears in user code.  */
  if (0)
    YYERROR;
  ++yynerrs;

  /* Do not reclaim the symbols of the rule whose action triggered
     this YYERROR.  */
  YYPOPSTACK (yylen);
  yylen = 0;
  YY_STACK_PRINT (yyss, yyssp);
  yystate = *yyssp;
  goto yyerrlab1;


/*-------------------------------------------------------------.
| yyerrlab1 -- common code for both syntax error and YYERROR.  |
`-------------------------------------------------------------*/
yyerrlab1:
  yyerrstatus = 3;      /* Each real token shifted decrements this.  */

  /* Pop stack until we find a state that shifts the error token.  */
  for (;;)
    {
      yyn = yypact[yystate];
      if (!yypact_value_is_default (yyn))
        {
          yyn += YYSYMBOL_YYerror;
          if (0 <= yyn && yyn <= YYLAST && yycheck[yyn] == YYSYMBOL_YYerror)
            {
              yyn = yytable[yyn];
              if (0 < yyn)
                break;
            }
        }

      /* Pop the current state because it cannot handle the error token.  */
      if (yyssp == yyss)
        YYABORT;


      yydestruct ("Error: popping",
                  YY_ACCESSING_SYMBOL (yystate), yyvsp);
      YYPOPSTACK (1);
      yystate = *yyssp;
      YY_STACK_PRINT (yyss, yyssp);
    }

  YY_IGNORE_MAYBE_UNINITIALIZED_BEGIN
  *++yyvsp = yylval;
  YY_IGNORE_MAYBE_UNINITIALIZED_END


  /* Shift the error token.  */
  YY_SYMBOL_PRINT ("Shifting", YY_ACCESSING_SYMBOL (yyn), yyvsp, yylsp);

  yystate = yyn;
  goto yynewstate;


/*-------------------------------------.
| yyacceptlab -- YYACCEPT comes here.  |
`-------------------------------------*/
yyacceptlab:
  yyresult = 0;
  goto yyreturnlab;


/*-----------------------------------.
| yyabortlab -- YYABORT comes here.  |
`-----------------------------------*/
yyabortlab:
  yyresult = 1;
  goto yyreturnlab;


/*-----------------------------------------------------------.
| yyexhaustedlab -- YYNOMEM (memory exhaustion) comes here.  |
`-----------------------------------------------------------*/
yyexhaustedlab:
  yyerror (YY_("memory exhausted"));
  yyresult = 2;
  goto yyreturnlab;


/*----------------------------------------------------------.
| yyreturnlab -- parsing is finished, clean up and return.  |
`----------------------------------------------------------*/
yyreturnlab:
  if (yychar != YYEMPTY)
    {
      /* Make sure we have latest lookahead translation.  See comments at
         user semantic actions for why this is necessary.  */
      yytoken = YYTRANSLATE (yychar);
      yydestruct ("Cleanup: discarding lookahead",
                  yytoken, &yylval);
    }
  /* Do not reclaim the symbols of the rule whose action triggered
     this YYABORT or YYACCEPT.  */
  YYPOPSTACK (yylen);
  YY_STACK_PRINT (yyss, yyssp);
  while (yyssp != yyss)
    {
      yydestruct ("Cleanup: popping",
                  YY_ACCESSING_SYMBOL (+*yyssp), yyvsp);
      YYPOPSTACK (1);
    }
#ifndef yyoverflow
  if (yyss != yyssa)
    YYSTACK_FREE (yyss);
#endif

  return yyresult;
}

#line 724 "testpatterny.y"

