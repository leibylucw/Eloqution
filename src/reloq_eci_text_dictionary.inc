/* Text replacements from NVDA speech dictionaries. They run on the joined
 * request before Unicode admission, word segmentation and the Eloquence
 * volumes. ECI tags, spelled text and text the host has already protected
 * stay as they are. */
struct eci_text_dictionary {
    struct eci_text_dictionary *next;
    struct reloq_nvda_speech *entries;
    int language; /* 0 for every language */
};
struct text_replacement {
    unsigned char *text,*modes,*guards;
    size_t length,*map; /* map[i]: output offset for input byte i */
    int changed;
};
static void clear_text_dictionaries(struct reloq_eci_engine *e)
{
    while(e->text_dictionaries) {
        struct eci_text_dictionary *next=e->text_dictionaries->next;
        reloq_nvda_speech_free(e->text_dictionaries->entries);
        free(e->text_dictionaries);e->text_dictionaries=next;
    }
}
static void free_text_replacement(struct text_replacement *r)
{
    free(r->text);free(r->modes);free(r->guards);free(r->map);
    *r=(struct text_replacement){0};
}
static int append_replacement(struct text_replacement *r,size_t *capacity,
    const unsigned char *text,size_t n,int mode,int guard)
{
    if(n>SIZE_MAX-r->length-2)return -1;
    if(r->length+n+2>*capacity) {
        size_t next=r->length+n+2;
        if(next<=SIZE_MAX/2)next*=2;
        unsigned char *a=realloc(r->text,next);if(!a)return -1;
        r->text=a;
        if(!(a=realloc(r->modes,next)))return -1;
        r->modes=a;
        if(!(a=realloc(r->guards,next)))return -1;
        r->guards=a;*capacity=next;
    }
    if(n) {
        memcpy(r->text+r->length,text,n);
        memset(r->modes+r->length,mode,n);memset(r->guards+r->length,guard,n);
    }
    r->length+=n;return 0;
}
/* Apply every dictionary for this language in the order it was added. A
 * failed replacement leaves the text as it was, so speech continues. */
static int replace_run(const struct reloq_eci_engine *e,int language,
    const unsigned char *text,size_t n,struct text_replacement *r,size_t *capacity,size_t *map)
{
    char *current=NULL;size_t length=n;
    for(size_t i=0;i<=n;++i)map[i]=i;
    for(const struct eci_text_dictionary *d=e->text_dictionaries;d;d=d->next) {
        if(d->language&&d->language!=language)continue;
        char *next=NULL;size_t next_length=0,*offsets=NULL;int matched=0;
        if(!reloq_nvda_speech_apply(d->entries,current?current:(const char *)text,length,
            &next,&next_length,&offsets,&matched))continue;
        if(!matched){free(next);free(offsets);continue;}
        for(size_t i=0;i<=n;++i)map[i]=offsets[map[i]];
        free(offsets);free(current);current=next;length=next_length;r->changed=1;
    }
    size_t base=r->length;
    int status=append_replacement(r,capacity,current?(const unsigned char *)current:text,length,0,0);
    for(size_t i=0;i<=n;++i)map[i]+=base;
    free(current);return status;
}
/* Returns 0, or -1 without memory. `out` stays empty when nothing changed. */
static int replace_text(const struct reloq_eci_engine *e,const unsigned char *text,size_t length,
    const unsigned char *modes,const unsigned char *guards,int in_context,struct text_replacement *out)
{
    *out=(struct text_replacement){0};
    if(!e->text_dictionaries||!length||length>=SIZE_MAX/sizeof(size_t))return 0;
    /* A single character is a spelling request, as in the admission below. */
    size_t at=0;uint32_t cp=0;
    if(!in_context&&reloq_utf8_next(text,length,&at,&cp)==1&&at==length)return 0;
    size_t capacity=0;int language=e->language,spelling=0;
    out->map=malloc((length+1)*sizeof *out->map);
    if(!out->map)return -1;
    for(at=0;at<length;) {
        struct reloq_inline_tag tag={0};
        if(e->process_tags)tag=source_tag(text,length,modes,at);
        size_t end=at+(tag.length?tag.length:1);
        int mode=modes?modes[at]:0,guard=guards?guards[at]:0;
        if(tag.kind==RELOQ_TAG_SPELL)spelling=tag.value;
        else if(tag.kind==RELOQ_TAG_LANGUAGE&&reloq61_language_supported(tag.value))language=tag.value;
        if(tag.length||mode||guard||spelling) {
            for(size_t i=at;i<end;++i)out->map[i]=out->length+(i-at);
            if(append_replacement(out,&capacity,text+at,end-at,mode,guard))goto fail;
            at=end;continue;
        }
        while(end<length&&!(modes&&modes[end])&&!(guards&&guards[end])&&
              !(e->process_tags&&text[end]=='`'&&source_tag(text,length,modes,end).length))++end;
        if(replace_run(e,language,text+at,end-at,out,&capacity,out->map+at))goto fail;
        at=end;
    }
    out->map[length]=out->length;
    if(!out->changed){free_text_replacement(out);return 0;}
    /* Entries may remove everything; the request still delivers its marks. */
    if(!out->length&&append_replacement(out,&capacity,(const unsigned char *)" ",1,0,0))goto fail;
    out->text[out->length]=0;out->guards[out->length]=out->guards[out->length+1]=0;
    return 0;
fail:free_text_replacement(out);return -1;
}
/* The last input byte whose replacement starts at or before an offset. */
static int original_offset(const size_t *map,size_t length,int offset)
{
    if(!map||offset<0)return offset;
    size_t at=0;
    while(at<length&&map[at+1]<=(size_t)offset)++at;
    return diagnostic_offset(at,length);
}

int ECICALL eciCheckTextDictionary(const void *utf8,size_t bytes,int *lines,int room,int *invalid)
{
    struct reloq_nvda_speech *entries=reloq_nvda_speech_new();
    int usable=reloq_nvda_speech_add_usable(entries,utf8,bytes,lines,room,invalid);
    reloq_nvda_speech_free(entries);return usable;
}

int ECICALL eciAddTextDictionary(ECIHand handle,int language,const void *utf8,size_t bytes)
{
    struct reloq_eci_engine *e=handle;
    if(!e||epoch_get(&e->busy))return eci_refuse(e,0);
    language&=~0xff00;
    if((!utf8&&bytes)||(language&&!reloq61_language_supported(language))) {
        eci_error(e,RELOQ_ECI_INVALID);return 0;
    }
    struct eci_text_dictionary *d=calloc(1,sizeof *d);
    if(d)d->entries=reloq_nvda_speech_new();
    if(!d||!d->entries){free(d);eci_error(e,RELOQ_ECI_MEMORY);return 0;}
    int invalid=0,usable=reloq_nvda_speech_add_usable(d->entries,utf8,bytes,NULL,0,&invalid);
    if(usable<0||(!usable&&invalid)) {
        reloq_nvda_speech_free(d->entries);free(d);eci_error(e,RELOQ_ECI_INVALID);return 0;
    }
    d->language=language;
    struct eci_text_dictionary **last=&e->text_dictionaries;
    while(*last)last=&(*last)->next;
    *last=d;eci_error(e,RELOQ_ECI_OK);return 1;
}

int ECICALL eciClearTextDictionaries(ECIHand handle)
{
    struct reloq_eci_engine *e=handle;
    if(!e||epoch_get(&e->busy))return eci_refuse(e,0);
    clear_text_dictionaries(e);eci_error(e,RELOQ_ECI_OK);return 1;
}
